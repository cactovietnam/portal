-- inventory.lua: chạy bằng loadstring, webhook đặt ở getgenv().WEBHOOK
local WEBHOOK = getgenv().WEBHOOK
assert(WEBHOOK, "Chua dat getgenv().WEBHOOK")
local ACCOUNT_OVERRIDE = nil -- đặt tên nếu khác tên đăng nhập Roblox
local INTERVAL = 60 -- giây

if not game:IsLoaded() then game.Loaded:Wait() end

-- Chạy lại thì bản cũ tự dừng, không bao giờ có hai bản cùng gửi
local env = getgenv()
env.PORTAL_RUN = (env.PORTAL_RUN or 0) + 1
local RUN = env.PORTAL_RUN

local ACCOUNT = ACCOUNT_OVERRIDE or game:GetService("Players").LocalPlayer.Name
local function log(msg) print("[portal] " .. msg) end

local HttpService = game:GetService("HttpService")
local send = request or http_request or (syn and syn.request)
assert(send and getgc, "Executor không hỗ trợ request/getgc")

-- Tìm bảng inventory (có khóa unique_items) trong bộ nhớ client
local function findUniqueItems()
    -- Có thể có nhiều bản kho đồ trong bộ nhớ (kể cả bản cũ): xét hết rồi chọn bản mới nhất
    local best, bestNewest, bestCount
    local seenTables, found = {}, {}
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
                table.insert(found, n .. " món")
                -- ưu tiên bản có đồ mới hơn; bằng nhau thì bản ít món hơn (đã trừ đồ dùng rồi)
                if not best or newest > bestNewest or (newest == bestNewest and n < bestCount) then
                    best, bestNewest, bestCount = items, newest, n
                end
            end
        end
    end
    if #found > 1 then log("thấy " .. #found .. " bản kho đồ: " .. table.concat(found, ", ")) end
    return best
end

-- Đổi item_id thành tên hiển thị
local names = {
    portal_item__skypiea = "Sky Portal",
    portal_item__shibuya = "Shibuya Portal",
    portal_item__arena_challenge = "Zombified Boss Portal",
    portal_summer2_secret = "Explosion Mage's Portal",
}
local function nameOf(id)
    if names[id] then return names[id] end
    for _, t in ipairs(getgc(true)) do
        if type(t) == "table" then
            local def = rawget(t, id)
            if type(def) == "table" and type(rawget(def, "name")) == "string" then
                names[id] = def.name
                return def.name
            end
        end
    end
    return id
end


-- ---------- MENU ----------
local request_mode -- "send" hoặc "scan" khi bấm nút
local auto = true
local setStatus = function() end

local function buildMenu()
    local parent = (gethui and gethui()) or game:GetService("CoreGui")
    local old = parent:FindFirstChild("PortalMenu")
    if old then old:Destroy() end

    local gui = Instance.new("ScreenGui")
    gui.Name = "PortalMenu"
    gui.ResetOnSpawn = false

    local function make(class, props)
        local o = Instance.new(class)
        for k, v in pairs(props) do o[k] = v end
        return o
    end
    local function button(text, y, parentFrame, color)
        local b = make("TextButton", {
            Text = text, Size = UDim2.new(1, -16, 0, 32), Position = UDim2.new(0, 8, 0, y),
            BackgroundColor3 = color or Color3.fromRGB(64, 68, 90), TextColor3 = Color3.new(1, 1, 1),
            Font = Enum.Font.GothamBold, TextSize = 14, BorderSizePixel = 0, Parent = parentFrame,
        })
        make("UICorner", { Parent = b })
        return b
    end

    local open = make("TextButton", {
        Text = "Portal", Size = UDim2.new(0, 70, 0, 30), Position = UDim2.new(0, 10, 0.4, 0),
        BackgroundColor3 = Color3.fromRGB(88, 101, 242), TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold, TextSize = 14, BorderSizePixel = 0, Parent = gui,
    })
    make("UICorner", { Parent = open })

    local frame = make("Frame", {
        Size = UDim2.new(0, 230, 0, 196), Position = UDim2.new(0, 10, 0.4, 36),
        BackgroundColor3 = Color3.fromRGB(30, 31, 40), BorderSizePixel = 0, Parent = gui,
    })
    make("UICorner", { Parent = frame })

    local label = make("TextLabel", {
        Text = "Đang khởi động...", Size = UDim2.new(1, -16, 0, 68), Position = UDim2.new(0, 8, 0, 6),
        BackgroundTransparency = 1, TextColor3 = Color3.new(1, 1, 1), TextWrapped = true,
        Font = Enum.Font.Gotham, TextSize = 13, Parent = frame,
    })

    local sendNow = button("Gửi ngay", 80, frame, Color3.fromRGB(46, 160, 90))
    local rescan = button("Quét lại", 118, frame)
    local toggle = button("Tự động: BẬT", 156, frame)

    open.MouseButton1Click:Connect(function() frame.Visible = not frame.Visible end)
    sendNow.MouseButton1Click:Connect(function() request_mode = "send" end)
    rescan.MouseButton1Click:Connect(function() request_mode = "scan" end)
    toggle.MouseButton1Click:Connect(function()
        auto = not auto
        toggle.Text = "Tự động: " .. (auto and "BẬT" or "TẮT")
    end)

    gui.Parent = parent
    setStatus = function(text) label.Text = text end
end

local ok_menu, err_menu = pcall(buildMenu)
if not ok_menu then warn("[portal] không tạo được menu:", err_menu) end

local function status(text)
    log(text)
    setStatus(text)
end

-- ---------- QUÉT VÀ GỬI ----------
local lastSent, pending, sentAt

-- trả về: xong hay chưa, thông báo
local function report(mode)
    setStatus("Đang tải kho đồ...")
    local items = findUniqueItems()
    if not items then return false, "Game chưa tải kho đồ, đang thử lại" end

    setStatus("Đang quét portal...")
    local count, seen, read = {}, 0, 0
    for _, item in pairs(items) do
        local id = type(item) == "table" and item.item_id
        if type(id) == "string" and id:lower():find("portal") then
            seen += 1
            local data = item._unique_item_data
            local portal = type(data) == "table" and data._unique_portal_data
            local tier = portal and tonumber(portal.portal_depth)
            if tier then
                read += 1
                local key = nameOf(id) .. " (Tier " .. tier .. ")"
                count[key] = (count[key] or 0) + 1
            end
        end
    end
    if seen > 0 and read == 0 then return false, "Không đọc được tier (game có thể đã cập nhật)" end

    local lines = {}
    for key, n in pairs(count) do table.insert(lines, key .. " x" .. n) end
    table.sort(lines)

    local current = ACCOUNT .. "\n" .. table.concat(lines, "\n")
    local saved = isfile and isfile("inventory_last.txt") and readfile("inventory_last.txt")
    if mode ~= "send" then
        if current == (saved or lastSent) then
            return true, "Đã gửi rồi, không có gì mới (" .. read .. " portal)" .. (sentAt and "\nGửi lúc " .. sentAt or "")
        end
        if mode == "auto" and current ~= pending then
            pending = current
            return true, "Thấy số mới (" .. read .. " portal), đang kiểm tra lại"
        end
    end

    setStatus("Đang gửi...")
    local res = send({
        Url = WEBHOOK,
        Method = "POST",
        Headers = { ["Content-Type"] = "application/json" },
        Body = HttpService:JSONEncode({ embeds = { {
            title = "INVENTORY PORTAL",
            description = "User : ||" .. ACCOUNT .. "||\n" .. (#lines > 0 and table.concat(lines, "\n") or "Không có portal"),
        } } }),
    })
    if not res or res.StatusCode >= 300 then
        return false, "Gửi lỗi, mã " .. tostring(res and res.StatusCode)
    end
    lastSent = current
    sentAt = os.date("%H:%M:%S")
    if writefile then writefile("inventory_last.txt", current) end
    return true, "Đã gửi " .. read .. " portal lúc " .. sentAt
end

log("đã chạy cho " .. ACCOUNT)
local nextRun = 0
while env.PORTAL_RUN == RUN do
    local mode = request_mode or (auto and os.clock() >= nextRun and "auto")
    if mode then
        request_mode = nil
        local ran, ok, msg = pcall(report, mode)
        if not ran then ok, msg = false, "Lỗi: " .. tostring(ok) end
        status(msg)
        local delay = INTERVAL
        if not ok then delay = 10 elseif msg:find("kiểm tra lại") then delay = 15 end
        nextRun = os.clock() + delay
    end
    task.wait(0.5)
end
