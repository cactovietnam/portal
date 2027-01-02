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

local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end
local WHITE, GREY, DIM = rgb(242, 244, 255), rgb(146, 152, 184), rgb(94, 100, 132)
local BG, SIDE, CARD = rgb(17, 18, 27), rgb(23, 24, 37), rgb(29, 31, 47)
local LINE, OFF = rgb(52, 55, 82), rgb(48, 51, 74)
local VIOLET, PINK, CYAN = rgb(124, 92, 255), rgb(224, 86, 190), rgb(56, 189, 248)
local GREEN, GOLD = rgb(46, 190, 120), rgb(245, 180, 60)
local W, H = 500, 370

local function tierColor(t)
    if t >= 12 then return rgb(239, 68, 96) end
    if t >= 10 then return GOLD end
    if t >= 8 then return PINK end
    if t >= 6 then return VIOLET end
    return rgb(90, 110, 160)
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

    local function make(class, props, radius)
        local o = Instance.new(class)
        for k, v in pairs(props) do if k ~= "Parent" then o[k] = v end end
        if radius then
            local c = Instance.new("UICorner")
            c.CornerRadius = UDim.new(0, radius)
            c.Parent = o
        end
        o.Parent = props.Parent
        return o
    end
    local function box(p, x, y, w, h, color, radius)
        return make("Frame", { Position = UDim2.new(0, x, 0, y), Size = UDim2.new(0, w, 0, h),
            BackgroundColor3 = color, BorderSizePixel = 0, Parent = p }, radius or 10)
    end
    local function label(p, text, x, y, w, h, size, color, bold, align)
        return make("TextLabel", { Text = text, Position = UDim2.new(0, x, 0, y), Size = UDim2.new(0, w, 0, h),
            BackgroundTransparency = 1, TextColor3 = color or WHITE, TextSize = size or 13,
            Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham, TextWrapped = true,
            TextXAlignment = align or Enum.TextXAlignment.Left, Parent = p })
    end
    local function button(p, text, x, y, w, h, color)
        return make("TextButton", { Text = text, Position = UDim2.new(0, x, 0, y), Size = UDim2.new(0, w, 0, h),
            BackgroundColor3 = color, TextColor3 = WHITE, Font = Enum.Font.GothamBold, TextSize = 13,
            BorderSizePixel = 0, Parent = p }, 9)
    end
    local function stroke(o, color, thickness)
        local s = Instance.new("UIStroke")
        s.Color, s.Thickness = color, thickness or 1
        s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        s.Parent = o
        return s
    end
    -- nền trắng + gradient để ra đúng màu
    local function gradient(o, a, b, angle)
        o.BackgroundColor3 = Color3.new(1, 1, 1)
        local g = Instance.new("UIGradient")
        g.Color = ColorSequence.new(a, b)
        g.Rotation = angle or 0
        g.Parent = o
    end

    -- nút nổi để mở menu
    local open = button(gui, "", 0, 0, 58, 58, VIOLET)
    open.Position = UDim2.new(0, 12, 0.3, 0)
    local oc = open:FindFirstChildOfClass("UICorner")
    if oc then oc.CornerRadius = UDim.new(1, 0) end
    gradient(open, VIOLET, PINK, 45)
    stroke(open, WHITE, 2)
    -- chữ để riêng: gradient đặt trên nút sẽ nhuộm luôn chữ của nút
    label(open, "GSVH", 0, 0, 58, 58, 14, WHITE, true, Enum.TextXAlignment.Center)

    -- menu ẩn sẵn khi vừa exec
    local win = box(gui, 0, 0, W, H, BG, 14)
    win.AnchorPoint = Vector2.new(0.5, 0.5)
    win.Position = UDim2.new(0.5, 0, 0.5, 0)
    win.Active = true
    win.Visible = false
    stroke(win, VIOLET, 1.5)
    local camera = workspace.CurrentCamera
    local scale = Instance.new("UIScale")
    local fit = camera and math.min(1, (camera.ViewportSize.Y - 40) / H, (camera.ViewportSize.X - 20) / W) or 1
    scale.Scale = fit
    scale.Parent = win

    -- thanh bên
    local side = box(win, 8, 8, 118, H - 16, SIDE, 10)
    local logo = box(side, 10, 10, 98, 40, VIOLET, 10)
    gradient(logo, VIOLET, PINK, 20)
    label(logo, "GSVH HUB", 0, 0, 98, 40, 15, WHITE, true, Enum.TextXAlignment.Center)
    local tabPortal = button(side, "Portal", 10, 64, 98, 36, OFF)
    local tabUnit = button(side, "Đổi Unit", 10, 106, 98, 36, OFF)
    label(side, "Tài khoản", 10, H - 70, 98, 14, 10, DIM, false, Enum.TextXAlignment.Center)
    local who = label(side, ACCOUNT, 6, H - 56, 106, 30, 11, GREY, true, Enum.TextXAlignment.Center)
    who.TextTruncate = Enum.TextTruncate.AtEnd

    local bar = box(win, 134, 8, 358, 36, BG)
    local title = label(bar, "", 4, 0, 300, 36, 17, WHITE, true)
    local close = button(bar, "—", 326, 3, 30, 30, OFF)

    local pagePortal = box(win, 134, 50, 358, 312, BG)
    local pageUnit = box(win, 134, 50, 358, 312, BG)

    -- trang Portal
    local function stat(x, name, color)
        local card = box(pagePortal, x, 0, 112, 52, CARD)
        box(card, 0, 10, 3, 32, color, 2)
        label(card, name, 12, 6, 96, 14, 10, GREY, true)
        return label(card, "-", 12, 20, 96, 28, 22, WHITE, true)
    end
    local total = stat(0, "TỔNG PORTAL", VIOLET)
    local kinds = stat(123, "SỐ LOẠI", PINK)
    local top = stat(246, "TIER CAO NHẤT", GOLD)
    local portalStatus = label(pagePortal, "Đang khởi động...", 4, 56, 350, 30, 12, CYAN)
    local list = make("ScrollingFrame", { Position = UDim2.new(0, 0, 0, 90), Size = UDim2.new(0, 358, 0, 176),
        BackgroundColor3 = SIDE, BorderSizePixel = 0, ScrollBarThickness = 4, ScrollBarImageColor3 = VIOLET,
        CanvasSize = UDim2.new(0, 0, 0, 0), Parent = pagePortal }, 10)
    local sendNow = button(pagePortal, "Gửi ngay", 0, 274, 114, 38, GREEN)
    local rescan = button(pagePortal, "Quét lại", 122, 274, 114, 38, VIOLET)
    local auto = button(pagePortal, "", 244, 274, 114, 38, OFF)

    -- trang Đổi Unit
    local rows = {}
    for i = 1, 6 do
        local card = box(pageUnit, 0, (i - 1) * 40, 358, 36, CARD, 9)
        local badge = box(card, 6, 6, 24, 24, VIOLET, 7)
        gradient(badge, VIOLET, PINK, 45)
        label(badge, tostring(i), 0, 0, 24, 24, 13, WHITE, true, Enum.TextXAlignment.Center)
        local name = label(card, "...", 38, 2, 168, 22, 12, WHITE, true)
        name.TextTruncate = Enum.TextTruncate.AtEnd
        local count = label(card, "", 210, 2, 72, 22, 12, GREY, true, Enum.TextXAlignment.Right)
        local track = box(card, 38, 26, 244, 5, OFF, 3)
        local fill = box(track, 0, 0, 0, 5, WHITE, 3)
        gradient(fill, CYAN, VIOLET)
        local input = make("TextBox", { Text = tostring(config.target[i]), PlaceholderText = "mốc",
            Position = UDim2.new(0, 290, 0, 5), Size = UDim2.new(0, 62, 0, 26), BackgroundColor3 = BG,
            TextColor3 = WHITE, Font = Enum.Font.GothamBold, TextSize = 12, BorderSizePixel = 0,
            ClearTextOnFocus = false, Parent = card }, 7)
        stroke(input, LINE)
        input.FocusLost:Connect(function()
            config.target[i] = tostring(math.floor(tonumber(input.Text) or 0))
            input.Text = config.target[i]
            save()
        end)
        rows[i] = { name = name, count = count, fill = fill }
    end
    local swapStatus = label(pageUnit, "Đang tải unit...", 4, 240, 350, 30, 12, CYAN)
    local swapToggle = button(pageUnit, "", 0, 274, 175, 38, OFF)
    local swapNow = button(pageUnit, "Đổi ngay", 183, 274, 175, 38, VIOLET)

    local function paint()
        auto.Text = "Tự gửi: " .. (config.auto and "BẬT" or "TẮT")
        auto.BackgroundColor3 = config.auto and GREEN or OFF
        swapToggle.Text = "Tự đổi: " .. (config.on and "BẬT" or "TẮT")
        swapToggle.BackgroundColor3 = config.on and GREEN or OFF
    end
    paint()

    local function show(unit)
        pageUnit.Visible, pagePortal.Visible = unit, not unit
        tabUnit.BackgroundColor3 = unit and VIOLET or OFF
        tabPortal.BackgroundColor3 = unit and OFF or VIOLET
        title.Text = unit and "Tự đổi Unit" or "Kho Portal"
    end
    show(false)

    local TweenService = game:GetService("TweenService")
    local function setOpen(v)
        win.Visible = v
        if v then
            scale.Scale = fit * 0.85
            TweenService:Create(scale, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Scale = fit }):Play()
        end
    end

    -- kéo được cả menu lẫn nút nổi
    local UIS = game:GetService("UserInputService")
    local function isPointer(input)
        return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
    end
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
        if drag and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local d = input.Position - drag.from
            if math.abs(d.X) + math.abs(d.Y) > 8 then moved = true end
            local p = drag.pos
            if moved then drag.target.Position = UDim2.new(p.X.Scale, p.X.Offset + d.X, p.Y.Scale, p.Y.Offset + d.Y) end
        end
    end)
    UIS.InputEnded:Connect(function(input) if isPointer(input) then drag = nil end end)

    tabPortal.MouseButton1Click:Connect(function() show(false) end)
    tabUnit.MouseButton1Click:Connect(function() show(true) end)
    open.MouseButton1Click:Connect(function()
        if not moved then setOpen(not win.Visible) end
        moved = false
    end)
    close.MouseButton1Click:Connect(function() setOpen(false) end)
    sendNow.MouseButton1Click:Connect(function() request_mode = "send" end)
    rescan.MouseButton1Click:Connect(function() request_mode = "scan" end)
    auto.MouseButton1Click:Connect(function() config.auto = not config.auto paint() save() end)
    swapToggle.MouseButton1Click:Connect(function() config.on = not config.on paint() save() end)
    swapNow.MouseButton1Click:Connect(function() forceSwap = true end)

    gui.Parent = parent

    -- thông báo nhỏ, tự biến mất
    local toast = box(gui, 0, 0, 300, 38, SIDE)
    toast.AnchorPoint = Vector2.new(0.5, 0)
    toast.Position = UDim2.new(0.5, 0, 0, 12)
    stroke(toast, VIOLET)
    label(toast, "GSVH Hub đã chạy • bấm nút GSVH để mở", 0, 0, 300, 38, 12, WHITE, true, Enum.TextXAlignment.Center)
    task.delay(4, function() toast:Destroy() end)

    ui.portalStatus = function(s) portalStatus.Text = s end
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
            local row = box(list, 6, 6 + (i - 1) * 32, 342, 28, CARD, 8)
            local badge = box(row, 5, 4, 38, 20, tierColor(p.tier), 6)
            label(badge, "T" .. p.tier, 0, 0, 38, 20, 11, WHITE, true, Enum.TextXAlignment.Center)
            label(row, p.name, 52, 0, 230, 28, 12, WHITE).TextTruncate = Enum.TextTruncate.AtEnd
            label(row, "x" .. p.n, 282, 0, 50, 28, 13, CYAN, true, Enum.TextXAlignment.Right)
            table.insert(items, row)
        end
        if #parsed == 0 then
            table.insert(items, label(list, "Chưa có portal nào", 0, 70, 358, 24, 12, DIM, false, Enum.TextXAlignment.Center))
        end
        total.Text, kinds.Text, top.Text = tostring(sum), tostring(kind), best > 0 and ("T" .. best) or "-"
        list.CanvasSize = UDim2.new(0, 0, 0, #parsed * 32 + 10)
    end
    ui.row = function(i, name, count, ratio)
        rows[i].name.Text, rows[i].count.Text = name, count
        rows[i].count.TextColor3 = ratio >= 1 and GREEN or GREY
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
            ui.row(slot, nameOf(u.unit_id), takedowns(u) .. (target > 0 and (" / " .. target) or ""),
                target > 0 and math.min(1, takedowns(u) / target) or 0)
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

print("[hub] đã chạy cho " .. ACCOUNT)
task.spawn(portalLoop)
task.spawn(swapLoop)
