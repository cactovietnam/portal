-- GSVH Hub: Portal inventory + đổi unit. Webhook đặt ở getgenv().WEBHOOK
if not game:IsLoaded() then game.Loaded:Wait() end

local env = getgenv()
local WEBHOOK = env.WEBHOOK
assert(WEBHOOK, "Chua dat getgenv().WEBHOOK")
env.HUB_RUN = (env.HUB_RUN or 0) + 1
local RUN = env.HUB_RUN
-- dừng vòng lặp của 2 script cũ nếu đang chạy
env.PORTAL_RUN = (env.PORTAL_RUN or 0) + 1
env.SWAP_RUN = (env.SWAP_RUN or 0) + 1
local function alive() return env.HUB_RUN == RUN end

local HttpService = game:GetService("HttpService")
local send = request or http_request or (syn and syn.request)
assert(send and getgc, "Executor không hỗ trợ request/getgc")
local PLAYER = game:GetService("Players").LocalPlayer
local ACCOUNT = env.ACCOUNT or PLAYER.Name
-- mỗi tài khoản một bộ file riêng, để 2 tab trên 1 máy không đè lên nhau
local ID = tostring(PLAYER.UserId or ACCOUNT)
local LAST_INV = "inventory_last_" .. ID .. ".txt"

local function post(title, description, color)
    local res = send({
        Url = WEBHOOK, Method = "POST", Headers = { ["Content-Type"] = "application/json" },
        Body = HttpService:JSONEncode({ embeds = { { title = title, description = description, color = color } } }),
    })
    return res and res.StatusCode < 300, res and res.StatusCode
end

-- ---------- CẤU HÌNH ----------
local CONFIG = "unit_swap_" .. ID .. ".json"
local config = { on = false, auto = true, target = { "0", "0", "0", "0", "0", "0" } }
if isfile and isfile(CONFIG) then
    local ok, saved = pcall(HttpService.JSONDecode, HttpService, readfile(CONFIG))
    if ok and saved.target then
        config = saved
        if config.auto == nil then config.auto = true end
    end
end
-- mục cài đặt menu, file cũ chưa có thì lấy mặc định
for key, value in pairs({ hide = true, notify = true, size = 1, opacity = 0.93 }) do
    if config[key] == nil then config[key] = value end
end
local function save()
    if writefile then writefile(CONFIG, HttpService:JSONEncode(config)) end
end

-- ---------- DỮ LIỆU GAME ----------
local names = {
    portal_item__skypiea = "Sky Portal",
    portal_item__shibuya = "Shibuya Portal",
    portal_item__arena_challenge = "Zombified Boss Portal",
    portal_summer2_secret = "Explosion Mage's Portal",
}
local defs -- bảng định nghĩa unit/vật phẩm đã tìm thấy
local function nameOf(id)
    if names[id] then return names[id] end
    local d = defs and rawget(defs, id)
    if type(d) == "table" and type(rawget(d, "name")) == "string" then
        names[id] = d.name
        return d.name
    end
    for _, t in ipairs(getgc(true)) do
        if type(t) == "table" then
            local def = rawget(t, id)
            if type(def) == "table" and type(rawget(def, "name")) == "string" then
                names[id], defs = def.name, t
                return def.name
            end
        end
    end
    names[id] = id -- không tìm thấy thì dùng mã, khỏi quét lại
    return id
end

local function findUniqueItems()
    local best, bestNewest, bestCount
    local seenTables = {}
    for _, t in ipairs(getgc(true)) do
        if type(t) == "table" and rawget(t, "normal_items") then
            local items = rawget(t, "unique_items")
            if type(items) == "table" and next(items) and not seenTables[items] then
                seenTables[items] = true
                local newest, n = 0, 0
                for _, item in pairs(items) do
                    n = n + 1
                    local time = type(item) == "table" and tonumber(item._creation_time) or 0
                    if time > newest then newest = time end
                end
                if not best or newest > bestNewest or (newest == bestNewest and n < bestCount) then
                    best, bestNewest, bestCount = items, newest, n
                end
            end
        end
    end
    return best
end

local collection, collectionAt = nil, 0
local function getUnits()
    if collection and os.clock() - collectionAt < 60 and rawget(collection, "owned_units") then
        return collection.owned_units
    end
    for _, t in ipairs(getgc(true)) do
        if type(t) == "table" and rawget(t, "equipped_units") then
            local units = rawget(t, "owned_units")
            if type(units) == "table" and next(units) then
                collection, collectionAt = t, os.clock()
                return units
            end
        end
    end
end

-- ---------- GIAO DIỆN ----------
local ui = { portalStatus = function() end, portalList = function() end, swapStatus = function() end, row = function() end }
local request_mode, forceSwap = nil, false
-- đang nối thẳng với bot thì khỏi gửi webhook portal và takedown
local linkedAt = 0
local function linked() return os.clock() - linkedAt < 45 end

local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end
local WHITE, GREY, DIM = rgb(235, 236, 244), rgb(150, 152, 168), rgb(105, 107, 124)
local BG, SIDE, CARD = rgb(16, 16, 22), rgb(23, 23, 31), rgb(31, 31, 41)
local SEL, LINE, OFF = rgb(46, 46, 60), rgb(52, 52, 68), rgb(62, 62, 78)
local ACCENT, KNOB_ON = rgb(208, 202, 245), rgb(34, 30, 68)
local GREEN, GOLD, RED, PINK, VIOLET = rgb(80, 200, 140), rgb(235, 175, 70), rgb(230, 85, 105), rgb(205, 100, 175), rgb(130, 110, 235)
local W, H = 540, 362

local function tierColor(t)
    if t >= 12 then return RED end
    if t >= 10 then return GOLD end
    if t >= 8 then return PINK end
    if t >= 6 then return VIOLET end
    return rgb(92, 106, 148)
end

local function buildMenu()
    local parent = (gethui and gethui()) or game:GetService("CoreGui")
    for _, n in ipairs({ "PortalMenu", "SwapMenu", "GSVHHub" }) do
        local old = parent:FindFirstChild(n)
        if old then old:Destroy() end
    end
    local gui = Instance.new("ScreenGui")
    gui.Name = "GSVHHub"
    gui.ResetOnSpawn = false
    local TweenService = game:GetService("TweenService")
    local UIS = game:GetService("UserInputService")

    local function make(class, props, radius)
        local o = Instance.new(class)
        for k, v in pairs(props) do if k ~= "Parent" then o[k] = v end end
        if radius then
            local c = Instance.new("UICorner")
            c.CornerRadius = radius == "full" and UDim.new(1, 0) or UDim.new(0, radius)
            c.Parent = o
        end
        o.Parent = props.Parent
        return o
    end
    local function box(p, x, y, w, h, color, radius)
        return make("Frame", { Position = UDim2.new(0, x, 0, y), Size = UDim2.new(0, w, 0, h),
            BackgroundColor3 = color, BorderSizePixel = 0, Parent = p }, radius or 8)
    end
    local function clear(p, x, y, w, h)
        local f = box(p, x, y, w, h, BG)
        f.BackgroundTransparency = 1
        return f
    end
    local function label(p, text, x, y, w, h, size, color, bold, align)
        return make("TextLabel", { Text = text, Position = UDim2.new(0, x, 0, y), Size = UDim2.new(0, w, 0, h),
            BackgroundTransparency = 1, TextColor3 = color or WHITE, TextSize = size or 13,
            Font = bold and Enum.Font.GothamBold or Enum.Font.GothamMedium, TextWrapped = true,
            TextXAlignment = align or Enum.TextXAlignment.Left, Parent = p })
    end
    local function button(p, text, x, y, w, h, color, textColor, radius)
        return make("TextButton", { Text = text, Position = UDim2.new(0, x, 0, y), Size = UDim2.new(0, w, 0, h),
            BackgroundColor3 = color, TextColor3 = textColor or WHITE, Font = Enum.Font.GothamBold, TextSize = 12,
            BorderSizePixel = 0, AutoButtonColor = true, Parent = p }, radius or 8)
    end
    local function stroke(o, color, thickness)
        local s = Instance.new("UIStroke")
        s.Color, s.Thickness = color, thickness or 1
        s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        s.Parent = o
        return s
    end
    local function isPointer(input)
        return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
    end
    local function isMove(input)
        return input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch
    end

    local painters, inputs = {}, {}
    -- công tắc gạt
    local function switch(p, x, y, key, changed)
        local b = button(p, "", x, y, 42, 22, OFF, WHITE, "full")
        local knob = box(b, 3, 3, 16, 16, WHITE, "full")
        local function paint()
            local on = config[key] == true
            b.BackgroundColor3 = on and ACCENT or OFF
            knob.BackgroundColor3 = on and KNOB_ON or WHITE
            knob.Position = UDim2.new(0, on and 23 or 3, 0, 3)
        end
        paint()
        table.insert(painters, paint)
        b.MouseButton1Click:Connect(function()
            config[key] = not config[key]
            paint()
            save()
            if changed then changed() end
        end)
        return b
    end
    -- hàng cài đặt: tên, mô tả, công tắc bên phải
    local function option(p, y, name, desc, key, changed)
        local card = box(p, 0, y, 376, 46, CARD)
        label(card, name, 12, 5, 280, 18, 13, WHITE, true)
        label(card, desc, 12, 23, 300, 18, 11, GREY)
        switch(card, 322, 12, key, changed)
        return card
    end

    local sliding -- thanh trượt đang kéo
    local function slider(p, y, name, key, low, high, changed)
        local card = box(p, 0, y, 376, 54, CARD)
        label(card, name, 12, 6, 250, 18, 13, WHITE, true)
        local value = label(card, "", 264, 6, 100, 18, 12, GREY, true, Enum.TextXAlignment.Right)
        local track = box(card, 12, 36, 352, 4, OFF, "full")
        local fill = box(track, 0, 0, 0, 4, ACCENT, "full")
        local knob = box(track, 0, -5, 14, 14, WHITE, "full")
        local hit = button(card, "", 6, 26, 364, 26, CARD)
        hit.BackgroundTransparency = 1
        local function paint()
            local r = math.min(1, math.max(0, (config[key] - low) / (high - low)))
            fill.Size = UDim2.new(r, 0, 1, 0)
            knob.Position = UDim2.new(r, -7, 0, -5)
            value.Text = string.format("%.2f", config[key])
            changed()
        end
        local function set(x)
            local r = math.min(1, math.max(0, (x - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X)))
            config[key] = math.floor((low + r * (high - low)) * 100 + 0.5) / 100
            paint()
        end
        hit.InputBegan:Connect(function(input)
            if isPointer(input) then sliding = set set(input.Position.X) end
        end)
        paint()
    end

    -- nút nổi
    local open = button(gui, "", 0, 0, 52, 52, SIDE, WHITE, "full")
    open.Position = UDim2.new(0, 12, 0.3, 0)
    stroke(open, ACCENT, 2)
    label(open, "GSVH", 0, 0, 52, 52, 13, WHITE, true, Enum.TextXAlignment.Center)

    local win = box(gui, 0, 0, W, H, BG, 14)
    win.AnchorPoint = Vector2.new(0.5, 0.5)
    win.Position = UDim2.new(0.5, 0, 0.5, 0)
    win.Active = true
    win.Visible = not config.hide
    stroke(win, LINE)
    local camera = workspace.CurrentCamera
    local scale = Instance.new("UIScale")
    local fit = camera and math.min(1, (camera.ViewportSize.Y - 40) / H, (camera.ViewportSize.X - 20) / W) or 1
    scale.Scale = fit * config.size
    scale.Parent = win

    -- thanh bên
    local side = box(win, 6, 6, 142, H - 12, SIDE, 10)
    label(side, "GSVH Hub", 14, 10, 124, 20, 15, WHITE, true)
    label(side, "Anime Adventures", 14, 29, 124, 14, 10, DIM)

    local tabs, current = {}, 1
    local function tab(index, y, name, icon)
        local b = button(side, "", 6, y, 130, 32, SEL)
        local ic = clear(b, 10, 8, 16, 16)
        local parts = {}
        local function dot(x, yy, w, h, r)
            local f = box(ic, x, yy, w, h, GREY, r)
            table.insert(parts, f)
        end
        if icon == "portal" then
            local ring = box(ic, 2, 2, 12, 12, SIDE, "full")
            ring.BackgroundTransparency = 1
            table.insert(parts, stroke(ring, GREY, 2))
            dot(6, 6, 4, 4, "full")
        elseif icon == "unit" then
            dot(5, 0, 6, 6, "full")
            dot(2, 8, 12, 8, 4)
        else
            dot(1, 2, 14, 2, 1)
            dot(1, 7, 14, 2, 1)
            dot(1, 12, 14, 2, 1)
        end
        local text = label(b, name, 36, 0, 90, 32, 12, GREY, true)
        tabs[index] = { button = b, text = text, parts = parts }
        return b
    end
    label(side, "Chính", 14, 58, 100, 14, 10, DIM, true)
    local tabPortal = tab(1, 76, "Portal", "portal")
    local tabUnit = tab(2, 112, "Đổi Unit", "unit")
    label(side, "Khác", 14, 156, 100, 14, 10, DIM, true)
    local tabSet = tab(3, 174, "Cài đặt", "set")
    local who = label(side, ACCOUNT, 12, H - 40, 120, 20, 11, GREY, true)
    who.TextTruncate = Enum.TextTruncate.AtEnd
    local link = label(side, env.SERVER and "Bot: đang nối..." or "", 12, H - 60, 120, 18, 10, DIM, true)

    local bar = clear(win, 156, 6, 376, 44)
    local title = label(bar, "", 2, 4, 300, 20, 15, WHITE, true)
    local sub = label(bar, "", 2, 24, 320, 16, 11, GREY)
    local close = button(bar, "—", 346, 6, 30, 28, CARD)

    local pagePortal = clear(win, 156, 54, 376, 302)
    local pageUnit = clear(win, 156, 54, 376, 302)
    local pageSet = clear(win, 156, 54, 376, 302)

    -- trang Portal
    local function stat(x, name, color)
        local card = box(pagePortal, x, 0, 120, 46, CARD)
        label(card, name, 10, 4, 104, 14, 10, GREY, true)
        return label(card, "-", 10, 18, 104, 24, 19, color, true)
    end
    local total = stat(0, "Tổng portal", WHITE)
    local kinds = stat(128, "Số loại", ACCENT)
    local top = stat(256, "Tier cao nhất", GOLD)
    option(pagePortal, 52, "Tự gửi", "Gửi webhook khi số portal thay đổi", "auto")
    local list = make("ScrollingFrame", { Position = UDim2.new(0, 0, 0, 104), Size = UDim2.new(0, 376, 0, 136),
        BackgroundColor3 = SIDE, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = ACCENT,
        CanvasSize = UDim2.new(0, 0, 0, 0), Parent = pagePortal }, 8)
    local portalStatus = label(pagePortal, "Đang khởi động...", 4, 244, 370, 18, 11, GREY)
    local sendNow = button(pagePortal, "Gửi ngay", 0, 266, 184, 32, ACCENT, KNOB_ON)
    local rescan = button(pagePortal, "Quét lại", 192, 266, 184, 32, SEL)

    -- trang Đổi Unit
    local rows = {}
    for i = 1, 6 do
        local card = box(pageUnit, 0, (i - 1) * 37, 376, 33, CARD)
        label(card, tostring(i), 8, 0, 16, 33, 13, DIM, true, Enum.TextXAlignment.Center)
        local name = label(card, "...", 32, 2, 132, 20, 12, WHITE, true)
        local ready = label(card, "", 166, 2, 62, 20, 10, GREEN, true, Enum.TextXAlignment.Right)
        name.TextTruncate = Enum.TextTruncate.AtEnd
        local count = label(card, "", 230, 2, 74, 20, 11, GREY, true, Enum.TextXAlignment.Right)
        local track = box(card, 32, 25, 272, 3, OFF, "full")
        local fill = box(track, 0, 0, 0, 3, ACCENT, "full")
        local input = make("TextBox", { Text = tostring(config.target[i]), PlaceholderText = "mốc",
            Position = UDim2.new(0, 312, 0, 5), Size = UDim2.new(0, 58, 0, 23), BackgroundColor3 = BG,
            TextColor3 = WHITE, Font = Enum.Font.GothamBold, TextSize = 12, BorderSizePixel = 0,
            ClearTextOnFocus = false, Parent = card }, 6)
        stroke(input, LINE)
        input.FocusLost:Connect(function()
            config.target[i] = tostring(math.floor(tonumber(input.Text) or 0))
            input.Text = config.target[i]
            save()
        end)
        rows[i] = { name = name, count = count, fill = fill, ready = ready }
        inputs[i] = input
    end
    local swapCard = box(pageUnit, 0, 226, 376, 46, CARD)
    label(swapCard, "Tự đổi", 12, 5, 180, 18, 13, WHITE, true)
    label(swapCard, "Đổi khi đủ takedown", 12, 23, 200, 18, 11, GREY)
    local swapNow = button(swapCard, "Đổi ngay", 226, 9, 82, 28, SEL)
    switch(swapCard, 322, 12, "on")
    local swapStatus = label(pageUnit, "Đang tải unit...", 4, 276, 370, 24, 11, GREY)

    -- trang Cài đặt
    option(pageSet, 0, "Ẩn menu khi exec", "Chạy script xong chỉ hiện nút GSVH", "hide")
    option(pageSet, 52, "Thông báo", "Hiện dòng báo nhỏ khi script chạy", "notify")
    slider(pageSet, 104, "Cỡ menu", "size", 0.6, 1.2, function()
        if not sliding then scale.Scale = fit * config.size end
    end)
    slider(pageSet, 164, "Độ đậm của nền", "opacity", 0.5, 1, function()
        win.BackgroundTransparency = 1 - config.opacity
        side.BackgroundTransparency = 1 - config.opacity
    end)

    local names_tab = { { "Portal", "Kho portal và gửi webhook" }, { "Đổi Unit", "Đặt mốc takedown cho từng slot" }, { "Cài đặt", "Tuỳ chỉnh menu" } }
    local function show(index)
        current = index
        pagePortal.Visible, pageUnit.Visible, pageSet.Visible = index == 1, index == 2, index == 3
        for i, t in ipairs(tabs) do
            local on = i == index
            t.button.BackgroundTransparency = on and 0 or 1
            t.text.TextColor3 = on and WHITE or GREY
            for _, part in ipairs(t.parts) do
                if part.ClassName == "UIStroke" then part.Color = on and ACCENT or GREY
                else part.BackgroundColor3 = on and ACCENT or GREY end
            end
        end
        title.Text, sub.Text = names_tab[index][1], names_tab[index][2]
    end
    show(1)

    local function setOpen(v)
        win.Visible = v
        if v then
            scale.Scale = fit * config.size * 0.9
            TweenService:Create(scale, TweenInfo.new(0.18), { Scale = fit * config.size }):Play()
        end
    end

    -- kéo được cả menu lẫn nút nổi
    local drag, moved
    local function draggable(handle, target)
        handle.InputBegan:Connect(function(input)
            if isPointer(input) then
                drag, moved = { target = target, from = input.Position, pos = target.Position }, false
            end
        end)
    end
    draggable(bar, win)
    draggable(open, open)
    UIS.InputChanged:Connect(function(input)
        if not isMove(input) then return end
        if sliding then return sliding(input.Position.X) end
        if not drag then return end
        local d = input.Position - drag.from
        if math.abs(d.X) + math.abs(d.Y) > 8 then moved = true end
        local p = drag.pos
        if moved then drag.target.Position = UDim2.new(p.X.Scale, p.X.Offset + d.X, p.Y.Scale, p.Y.Offset + d.Y) end
    end)
    UIS.InputEnded:Connect(function(input)
        if not isPointer(input) then return end
        if sliding then
            sliding = nil
            scale.Scale = fit * config.size -- đổi cỡ sau khi thả tay cho khỏi giật
            save()
        end
        drag = nil
    end)

    tabPortal.MouseButton1Click:Connect(function() show(1) end)
    tabUnit.MouseButton1Click:Connect(function() show(2) end)
    tabSet.MouseButton1Click:Connect(function() show(3) end)
    open.MouseButton1Click:Connect(function()
        if not moved then setOpen(not win.Visible) end
        moved = false
    end)
    close.MouseButton1Click:Connect(function() setOpen(false) end)
    sendNow.MouseButton1Click:Connect(function() request_mode = "send" end)
    rescan.MouseButton1Click:Connect(function() request_mode = "scan" end)
    swapNow.MouseButton1Click:Connect(function() forceSwap = true end)

    gui.Parent = parent

    if config.notify then
        local toast = box(gui, 0, 0, 300, 36, SIDE)
        toast.AnchorPoint = Vector2.new(0.5, 0)
        toast.Position = UDim2.new(0.5, 0, 0, 12)
        stroke(toast, LINE)
        label(toast, "GSVH Hub đã chạy • bấm nút GSVH", 0, 0, 300, 36, 12, WHITE, true, Enum.TextXAlignment.Center)
        task.delay(4, function() toast:Destroy() end)
    end

    ui.portalStatus = function(s) portalStatus.Text = s end
    ui.link = function(s, ok) link.Text, link.TextColor3 = s, ok and GREEN or RED end
    ui.refresh = function()
        for _, paint in ipairs(painters) do paint() end
        for i, input in ipairs(inputs) do input.Text = tostring(config.target[i]) end
    end
    ui.swapStatus = function(s) swapStatus.Text = s end
    local items = {}
    ui.portalList = function(lines)
        for _, o in ipairs(items) do o:Destroy() end
        items = {}
        local parsed = {}
        for _, line in ipairs(lines) do
            local name, tier, n = line:match("^(.-) %(Tier (%d+)%) x(%d+)$")
            if name then table.insert(parsed, { name = name, tier = tonumber(tier), n = tonumber(n) }) end
        end
        table.sort(parsed, function(a, b)
            if a.tier ~= b.tier then return a.tier > b.tier end
            return a.name < b.name
        end)
        local sum, names_seen, kind, best = 0, {}, 0, 0
        for i, p in ipairs(parsed) do
            sum, best = sum + p.n, math.max(best, p.tier)
            if not names_seen[p.name] then names_seen[p.name], kind = true, kind + 1 end
            local row = box(list, 5, 5 + (i - 1) * 30, 362, 26, CARD, 6)
            local badge = box(row, 5, 4, 34, 18, tierColor(p.tier), 5)
            label(badge, "T" .. p.tier, 0, 0, 34, 18, 10, WHITE, true, Enum.TextXAlignment.Center)
            label(row, p.name, 48, 0, 250, 26, 12, WHITE).TextTruncate = Enum.TextTruncate.AtEnd
            label(row, "x" .. p.n, 302, 0, 50, 26, 12, ACCENT, true, Enum.TextXAlignment.Right)
            table.insert(items, row)
        end
        if #parsed == 0 then
            table.insert(items, label(list, "Chưa có portal nào", 0, 56, 376, 22, 12, DIM, false, Enum.TextXAlignment.Center))
        end
        total.Text, kinds.Text, top.Text = tostring(sum), tostring(kind), best > 0 and ("T" .. best) or "-"
        list.CanvasSize = UDim2.new(0, 0, 0, #parsed * 30 + 8)
    end
    ui.row = function(i, name, count, ratio, ready)
        rows[i].ready.Text = ready or ""
        rows[i].name.Text, rows[i].count.Text = name, count
        rows[i].count.TextColor3 = ratio >= 1 and GREEN or GREY
        rows[i].fill.BackgroundColor3 = ratio >= 1 and GREEN or ACCENT
        rows[i].fill.Size = UDim2.new(ratio, 0, 1, 0)
    end
end

local ok_menu, menu_err = pcall(buildMenu)
if not ok_menu then warn("[hub] không tạo được menu:", menu_err) end

local lastPrint = {}
local function status(kind, s)
    ui[kind .. "Status"](s)
    if lastPrint[kind] ~= s then print("[" .. kind .. "] " .. s) lastPrint[kind] = s end
end

-- ---------- PORTAL ----------
local lastSent, pending, sentAt

local function report(mode)
    ui.portalStatus("Đang tải kho đồ...")
    local items = findUniqueItems()
    if not items then return false, "Game chưa tải kho đồ, đang thử lại" end

    ui.portalStatus("Đang quét portal...")
    local count, seen, read = {}, 0, 0
    for _, item in pairs(items) do
        local id = type(item) == "table" and item.item_id
        if type(id) == "string" and id:lower():find("portal") then
            seen = seen + 1
            local data = item._unique_item_data
            local portal = type(data) == "table" and data._unique_portal_data
            local tier = portal and tonumber(portal.portal_depth)
            if tier then
                read = read + 1
                local key = nameOf(id) .. " (Tier " .. tier .. ")"
                count[key] = (count[key] or 0) + 1
            end
        end
    end
    if seen > 0 and read == 0 then return false, "Không đọc được tier (game có thể đã cập nhật)" end

    local lines = {}
    for key, n in pairs(count) do table.insert(lines, key .. " x" .. n) end
    table.sort(lines)
    ui.portalList(lines)

    local current = ACCOUNT .. "\n" .. table.concat(lines, "\n")
    local saved = isfile and isfile(LAST_INV) and readfile(LAST_INV)
    if mode ~= "send" then
        if current == (saved or lastSent) then
            return true, "Đã gửi rồi, không có gì mới (" .. read .. " portal)" .. (sentAt and " • gửi lúc " .. sentAt or "")
        end
        if mode == "auto" and current ~= pending then
            pending = current
            return true, "Thấy số mới (" .. read .. " portal), đang kiểm tra lại"
        end
    end

    if linked() and mode ~= "send" then return true, "Bot đang nhận trực tiếp (" .. read .. " portal)" end

    ui.portalStatus("Đang gửi...")
    local ok, code = post("INVENTORY PORTAL",
        "User : ||" .. ACCOUNT .. "||\n" .. (#lines > 0 and table.concat(lines, "\n") or "Không có portal"))
    if not ok then return false, "Gửi lỗi, mã " .. tostring(code) end
    lastSent, sentAt = current, os.date("%H:%M:%S")
    if writefile then writefile(LAST_INV, current) end
    return true, "Đã gửi " .. read .. " portal lúc " .. sentAt
end

-- ---------- TAKEDOWN (cho lệnh /takedown của bot) ----------
local tdAt = 0
local tdSent, tdSentAt -- chỉ nhớ trong phiên này: chạy lại script là gửi lại ngay
local TD_RESEND = 900 -- không đổi gì vẫn gửi lại sau 15 phút để bot không mất acc
local function reportTakedowns(force)
    if linked() then return end
    if not force and os.clock() < tdAt then return end
    local units = getUnits()
    if not units then return end
    local list = {}
    for _, u in pairs(units) do
        local td = tonumber(u.total_takedowns)
        if td and td > 0 then table.insert(list, { id = u.unit_id, td = td, slot = u.equipped_slot }) end
    end
    local lines = {}
    for _, u in ipairs(list) do
        table.insert(lines, nameOf(u.id):gsub("|", "/") .. " | " .. u.td .. (u.slot and (" | " .. u.slot) or ""))
    end
    table.sort(lines)
    local current = table.concat(lines, "\n")
    tdAt = os.clock() + 300 -- tối đa 5 phút một lần
    if #lines == 0 then return end
    if not force and current == tdSent and os.clock() - tdSentAt < TD_RESEND then return end

    local parts, chunk = {}, ""
    for _, line in ipairs(lines) do
        if #chunk + #line > 3500 then table.insert(parts, chunk) chunk = "" end
        chunk = chunk .. line .. "\n"
    end
    table.insert(parts, chunk)
    local batch = os.time()
    for i, part in ipairs(parts) do
        local ok, code = post("UNIT TAKEDOWN", "User : ||" .. ACCOUNT .. "||\nLô " .. batch .. " " .. i .. "/" .. #parts .. "\n" .. part)
        if not ok then
            warn("[takedown] gửi lỗi, mã " .. tostring(code))
            tdAt = os.clock() + 30
            return
        end
        task.wait(1)
    end
    tdSent, tdSentAt = current, os.clock()
    print("[takedown] đã gửi " .. #lines .. " unit")
end

local function portalLoop()
    local nextRun = 0
    while alive() do
        local mode = request_mode or (config.auto and os.clock() >= nextRun and "auto")
        if mode then
            request_mode = nil
            local ran, ok, msg = pcall(report, mode)
            if not ran then ok, msg = false, "Lỗi: " .. tostring(ok) end
            status("portal", msg)
            if mode == "send" then pcall(reportTakedowns, true) end
            local delay = 60
            if not ok then delay = 10 elseif msg:find("kiểm tra lại") then delay = 15 end
            nextRun = os.clock() + delay
        end
        if config.auto then
            local ran, e = pcall(reportTakedowns, false)
            if not ran then warn("[takedown] lỗi: " .. tostring(e)) end
        end
        task.wait(0.5)
    end
end

-- ---------- ĐỔI UNIT ----------
local equipRemote, unequipRemote
local blocked = {}

local function inSlot(units, slot)
    for _, u in pairs(units) do
        if tostring(u.equipped_slot) == tostring(slot) then return u end
    end
end
local function takedowns(u) return tonumber(u.total_takedowns) or 0 end

local function nextUnit(units, current, target)
    local best
    for _, u in pairs(units) do
        if u.unit_id == current.unit_id and u.uuid ~= current.uuid and not u.equipped_slot
            and takedowns(u) < target and (not best or takedowns(u) > takedowns(best)) then
            best = u
        end
    end
    return best
end

-- có bản kho unit nào đã ghi nhận unit này đang trang bị chưa (xét cả mọi bản trong bộ nhớ)
local function isEquipped(uuid)
    collection = nil
    for _, t in ipairs(getgc(true)) do
        if type(t) == "table" and rawget(t, "equipped_units") then
            local units = rawget(t, "owned_units")
            if type(units) == "table" then
                for _, u in pairs(units) do
                    if type(u) == "table" and u.uuid == uuid and u.equipped_slot then return true end
                end
            end
        end
    end
    return false
end

-- gọi lệnh của game và giữ lại câu trả lời để biết vì sao bị từ chối
local function call(remote, uuid)
    local result = { pcall(remote.InvokeServer, remote, uuid) }
    local ok = table.remove(result, 1)
    local encoded, text = pcall(HttpService.JSONEncode, HttpService, result)
    return (ok and "" or "LỖI ") .. (encoded and text or tostring(result[1]))
end

local COLOR_OK, COLOR_WARN, COLOR_ERR = 0x2ECC71, 0xFFA500, 0xE74C3C
local failed = {} -- mỗi slot chỉ gửi báo lỗi một lần

-- nhớ đội hình lần trước (kể cả sau khi vào lại game) để báo khi slot đổi con
local TEAM = "team_" .. ID .. ".json"
local team = {}
if isfile and isfile(TEAM) then
    local ok, saved = pcall(HttpService.JSONDecode, HttpService, readfile(TEAM))
    if ok and type(saved) == "table" then team = saved end
end

local function announce(slot, u)
    local key = tostring(slot)
    local old = team[key]
    if old and old.uuid == u.uuid then return end
    local new = { uuid = u.uuid, name = nameOf(u.unit_id), td = takedowns(u) }
    if old then
        local ok = post("✅ ĐÃ ĐỔI UNIT", "User : ||" .. ACCOUNT .. "||\n**Slot " .. slot .. "**\nCũ: " .. old.name
            .. " (" .. old.td .. " takedown)\nMới: " .. new.name .. " (" .. new.td .. " takedown)", COLOR_OK)
        if not ok then return end -- gửi lỗi thì lượt sau gửi lại
    end
    team[key] = new
    if writefile then writefile(TEAM, HttpService:JSONEncode(team)) end
end
local function swap(slot, current, new)
    status("swap", "Slot " .. slot .. ": đang đổi...")
    local off = call(unequipRemote, current.uuid)
    task.wait(1.5)
    local on = call(equipRemote, new.uuid)
    local done = false
    for _ = 1, 5 do
        task.wait(1)
        done = isEquipped(new.uuid)
        if done then break end
    end
    local header = "User : ||" .. ACCOUNT .. "||\nSlot " .. slot .. " • " .. nameOf(new.unit_id)
    if done then
        failed[slot] = nil
        status("swap", "Slot " .. slot .. ": đã đổi sang con " .. takedowns(new) .. " takedown")
        announce(slot, new)
    else
        if not isEquipped(current.uuid) then call(equipRemote, current.uuid) end
        blocked[slot] = os.clock() + 60
        status("swap", "Slot " .. slot .. ": đổi không được. Game trả lời gỡ=" .. off .. " gắn=" .. on)
        if not failed[slot] then
            failed[slot] = true
            post("❌ ĐỔI UNIT LỖI", header .. "\nGỡ: " .. off:sub(1, 300) .. "\nGắn: " .. on:sub(1, 300)
                .. "\nPlaceId: " .. tostring(game.PlaceId), COLOR_ERR)
        end
    end
end

-- trong các con cùng loại: bao nhiêu con đã đủ mốc, và tổng số con
local function countReady(units, unitId, target)
    local ready, total = 0, 0
    for _, u in pairs(units) do
        if u.unit_id == unitId then
            total = total + 1
            if takedowns(u) >= target then ready = ready + 1 end
        end
    end
    return ready, total
end

local reported = {} -- mỗi con hết hàng chỉ báo một lần
local function tick(force)
    local units = getUnits()
    if not units then return status("swap", "Game chưa tải kho unit") end
    local note, job
    for slot = 1, 6 do
        local u = inSlot(units, slot)
        local target = tonumber(config.target[slot]) or 0
        if not u then
            ui.row(slot, "Trống", "", 0)
        else
            announce(slot, u)
            local readyText
            if target > 0 then
                local ready, total = countReady(units, u.unit_id, target)
                readyText = "đủ " .. ready .. "/" .. total
            end
            ui.row(slot, nameOf(u.unit_id), takedowns(u) .. (target > 0 and (" / " .. target) or ""),
                target > 0 and math.min(1, takedowns(u) / target) or 0, readyText)
            if not job and (config.on or force) and target > 0 and takedowns(u) >= target
                and (force or os.clock() >= (blocked[slot] or 0)) then
                local new = nextUnit(units, u, target)
                if new then
                    job = { slot, u, new }
                else
                    note = "Slot " .. slot .. ": đủ mốc, hết con cùng loại chưa đủ"
                    if not reported[u.uuid] then
                        reported[u.uuid] = true
                        post("⚠️ HẾT UNIT ĐỂ ĐỔI", "User : ||" .. ACCOUNT .. "||\n" .. note .. " (" .. nameOf(u.unit_id) .. ")", COLOR_WARN)
                    end
                end
            end
        end
    end
    if job then return swap(job[1], job[2], job[3]) end
    status("swap", note or (config.on and "Đang theo dõi" or "Đang tắt tự đổi"))
end

local function swapLoop()
    local remotes = game:GetService("ReplicatedStorage"):WaitForChild("endpoints"):WaitForChild("client_to_server")
    equipRemote, unequipRemote = remotes:WaitForChild("equip_unit"), remotes:WaitForChild("unequip_unit")
    while alive() do
        local force = forceSwap
        forceSwap = false
        local ok, e = pcall(tick, force)
        if not ok then status("swap", "Lỗi: " .. tostring(e)) end
        for _ = 1, 20 do
            if forceSwap or not alive() then break end
            task.wait(0.5)
        end
    end
end

-- ---------- NỐI THẲNG VỚI BOT ----------
local itemsCache, itemsAt = nil, 0
local function snapshot()
    local body = { key = env.KEY, account = ACCOUNT, on = config.on, slots = {} }
    if not itemsCache or os.clock() - itemsAt > 30 then itemsCache, itemsAt = findUniqueItems(), os.clock() end
    if itemsCache then
        local count, seen, read = {}, 0, 0
        for _, item in pairs(itemsCache) do
            local id = type(item) == "table" and item.item_id
            if type(id) == "string" and id:lower():find("portal") then
                seen = seen + 1
                local data = item._unique_item_data
                local portal = type(data) == "table" and data._unique_portal_data
                local tier = portal and tonumber(portal.portal_depth)
                if tier then
                    read = read + 1
                    local key = nameOf(id) .. "\0" .. tier
                    count[key] = count[key] or { name = nameOf(id), tier = tier, n = 0 }
                    count[key].n = count[key].n + 1
                end
            end
        end
        if seen == 0 or read > 0 then
            local portals = {}
            for _, p in pairs(count) do table.insert(portals, p) end
            -- bảng rỗng bị mã hoá thành [] nên bot hiểu là không còn portal
            body.portals = portals
        end
    end
    local units = getUnits()
    if units then
        local list = {}
        for _, u in pairs(units) do
            local td = tonumber(u.total_takedowns)
            if td and td > 0 then table.insert(list, { name = (nameOf(u.unit_id):gsub("|", "/")), td = td, slot = u.equipped_slot }) end
        end
        body.units = list
        for slot = 1, 6 do
            local u = inSlot(units, slot)
            local target = tonumber(config.target[slot]) or 0
            local ready, total = 0, 0
            if u and target > 0 then ready, total = countReady(units, u.unit_id, target) end
            table.insert(body.slots, { slot = slot, name = u and nameOf(u.unit_id) or "Trống",
                td = u and takedowns(u) or 0, target = target, ready = ready, total = total })
        end
    end
    return body
end

local function run(c)
    local slot = tonumber(c.slot)
    if c.cmd == "target" and slot and slot >= 1 and slot <= 6 then
        config.target[slot] = tostring(math.floor(tonumber(c.value) or 0))
        save()
        return "đặt slot " .. slot .. " mốc " .. config.target[slot]
    elseif c.cmd == "auto" then
        config.on = c.value == true
        save()
        return config.on and "đã bật tự đổi" or "đã tắt tự đổi"
    elseif c.cmd == "swap" then
        forceSwap = true
        return "đang đổi các slot đủ mốc"
    elseif c.cmd == "scan" then
        request_mode, itemsCache, collection = "scan", nil, nil
        return "đã quét lại"
    end
    return "lệnh lạ: " .. tostring(c.cmd)
end

local function syncLoop()
    local url = tostring(env.SERVER):gsub("/+$", "") .. "/sync"
    local results, done = {}, {}
    while alive() do
        local ok, problem = pcall(function()
            local body = snapshot()
            body.results = results
            local res = send({ Url = url, Method = "POST", Headers = { ["Content-Type"] = "application/json" },
                Body = HttpService:JSONEncode(body) })
            if not res or res.StatusCode ~= 200 then
                error(res and res.StatusCode == 401 and "sai KEY" or ("mã " .. tostring(res and res.StatusCode)), 0)
            end
            local reply = HttpService:JSONDecode(res.Body)
            linkedAt, results = os.clock(), {}
            for _, c in ipairs(reply.commands or {}) do
                if not done[c.id] then done[c.id] = run(c) print("[bot] " .. done[c.id]) end
                table.insert(results, { id = c.id, text = done[c.id] })
            end
            if #results > 0 and ui.refresh then ui.refresh() end
        end)
        if ui.link then ui.link(ok and "Bot: đã nối" or "Bot: mất nối", ok) end
        if not ok then warn("[bot] không nối được:", problem) end
        task.wait(ok and 10 or 20)
    end
end

print("[hub] đã chạy cho " .. ACCOUNT)
if env.SERVER and env.KEY then task.spawn(syncLoop) end
task.spawn(portalLoop)
task.spawn(swapLoop)
