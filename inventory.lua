-- inventory.lua: gửi danh sách Portal đang có qua webhook (chỉ đọc)
-- Chờ game tải xong (cần khi đặt trong autoexec)
if not game:IsLoaded() then game.Loaded:Wait() end
task.wait(15)

local env = getgenv and getgenv() or {}
local WEBHOOK = env.WEBHOOK or ""
assert(WEBHOOK:find("^https://"), "Chua dat getgenv().WEBHOOK")
local ACCOUNT = env.ACCOUNT or game:GetService("Players").LocalPlayer.Name -- phải trùng tên ở dòng "User :"
local INTERVAL = 120 -- giây

local HttpService = game:GetService("HttpService")
local send = request or http_request or (syn and syn.request)
assert(send and getgc, "Executor không hỗ trợ request/getgc")

-- Tìm bảng inventory (có khóa unique_items) trong bộ nhớ client
local function findUniqueItems()
    for _, t in ipairs(getgc(true)) do
        if type(t) == "table" then
            local items = rawget(t, "unique_items")
            if type(items) == "table" and next(items) then return items end
        end
    end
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

local lastSent
local function report()
    local items = findUniqueItems()
    if not items then
        warn("Không tìm thấy inventory, KHÔNG gửi gì")
        return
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
        warn("Có portal nhưng không đọc được tier, KHÔNG gửi gì")
        return
    end
    print("Đọc được " .. read .. "/" .. seen .. " portal")
    -- Chỉ gửi khi số portal thay đổi (nhớ cả sau khi vào lại game)
    local current = ACCOUNT .. "\n" .. table.concat(lines, "\n")
    local saved = isfile and isfile("inventory_last.txt") and readfile("inventory_last.txt")
    if current == (saved or lastSent) then return true end

    local res = send({
        Url = WEBHOOK,
        Method = "POST",
        Headers = { ["Content-Type"] = "application/json" },
        Body = HttpService:JSONEncode({ embeds = { {
            title = "INVENTORY PORTAL",
            description = "User : ||" .. ACCOUNT .. "||\n" .. (#lines > 0 and table.concat(lines, "\n") or "Không có portal"),
        } } }),
    })
    print("Đã gửi inventory:", res and res.StatusCode)
    if not res or res.StatusCode >= 300 then return false end
    lastSent = current
    if writefile then writefile("inventory_last.txt", current) end
    return true
end

while true do
    local ok, result = pcall(report)
    if not ok then warn("Lỗi:", result) end
    task.wait((ok and result) and INTERVAL or 30) -- chưa gửi được thì thử lại sớm
end
