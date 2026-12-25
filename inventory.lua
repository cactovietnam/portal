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

local lastSent, pending
local function report()
    local items = findUniqueItems()
    if not items then
        return false, "game chưa tải kho đồ"
    end
    local count = {}
    local seen, read = 0, 0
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
    local lines = {}
    for key, n in pairs(count) do table.insert(lines, key .. " x" .. n) end
    table.sort(lines)
    if seen > 0 and read == 0 then
        return false, "không đọc được tier (game có thể đã cập nhật)"
    end
    -- Chỉ gửi khi số portal thay đổi (nhớ cả sau khi vào lại game)
    local current = ACCOUNT .. "\n" .. table.concat(lines, "\n")
    local saved = isfile and isfile("inventory_last.txt") and readfile("inventory_last.txt")
    if current == (saved or lastSent) then
        return true, "đọc " .. read .. " portal, không đổi nên không gửi"
    end

    -- Số mới phải đọc giống nhau 2 lần liền mới gửi, tránh số nhảy lung tung
    if current ~= pending then
        pending = current
        return true, "thấy số mới, kiểm tra lại lần nữa"
    end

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
        return false, "Discord từ chối, mã " .. tostring(res and res.StatusCode)
    end
    lastSent = current
    if writefile then writefile("inventory_last.txt", current) end
    return true, "đọc " .. read .. " portal, ĐÃ GỬI"
end

log("đã chạy cho " .. ACCOUNT)
local fails = 0
while env.PORTAL_RUN == RUN do
    local ran, ok, msg = pcall(report)
    if not ran then ok, msg = false, "lỗi: " .. tostring(ok) end
    if ok then
        fails = 0
        log(msg)
        task.wait(msg:find("kiểm tra lại") and 15 or INTERVAL)
    else
        fails += 1
        -- lúc mới vào game, kho đồ tải chậm là bình thường nên chỉ báo khi lỗi kéo dài
        if fails % 6 == 0 then warn("[portal] " .. msg .. ", vẫn đang thử lại") end
        task.wait(10)
    end
end
