-- GoodReturns Bengaluru retail rates in INR per gram.
local json = require("rapidjson")
local CACHE = "/mnt/us/koreader/settings/gold_rates.json"
local PAGE = "https://www.goodreturns.in/gold-rates/bangalore.html"
local HEADERS = "-H 'accept: */*' -H 'referer: " .. PAGE .. "' "
    .. "-H 'user-agent: Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36' "
    .. "-H 'x-oigt-header: GITPL' -H 'x-requested-with: XMLHttpRequest' "
local DAY, IST = 86400, 19800
local MORNING, EVENING = 11 * 3600, 23 * 3600
local MONTHS = {"January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December"}
local Gold = { records = {}, attempts = {} }

local function date(timestamp, offset)
    return os.date("!%Y-%m-%d", timestamp + IST + offset * DAY)
end

local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local body = f:read(16385)
    f:close()
    if body and #body <= 16384 then return body end
end

local function decode(body)
    if not body then return nil end
    local ok, data = pcall(json.decode, body)
    if ok and type(data) == "table" then
        return data
    end
end

local function grouped(value)
    return tostring(value):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end

local function price(value)
    if type(value) ~= "string" then return nil end
    local digits = value:match("^([%d,]+)$") or value:match("^₹([%d,]+)$")
    if not digits then return nil end
    local number = tonumber((digits:gsub(",", "")))
    if number and number > 0 and number < 9007199254740992
            and (digits == tostring(number) or digits == grouped(number)) then
        return number
    end
end

local function parse(data, requested)
    if type(data) ~= "table" or data.currency_symbol ~= "₹" then return nil end
    local year, month, day = requested:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    local month_name = MONTHS[tonumber(month)]
    if not month_name then return nil end
    local expected = string.format("%d %s %s", tonumber(day), month_name, year)
    local padded = string.format("%s %s %s", day, month_name, year)
    if data.current_date ~= expected and data.current_date ~= padded then return nil end
    local gold22, gold24 = price(data.gold_price_22K), price(data.gold_price_24K)
    if gold22 and gold24 then return { gold22 = gold22, gold24 = gold24 } end
end

function Gold:load()
    if self.loaded then return end
    self.loaded = true
    local cache = decode(read(CACHE))
    if not cache or type(cache.records) ~= "table" then return end
    for key, record in pairs(cache.records) do
        if type(key) == "string" and type(record) == "table"
                and type(record.fetched_at) == "number" and record.fetched_at > 0
                and record.fetched_at < math.huge then
            local rates = parse(record.response, key)
            if rates then
                record.rates = rates
                self.records[key] = record
            end
        end
    end
end

function Gold:save()
    local records = {}
    for key, record in pairs(self.records) do
        records[key] = { response = record.response, fetched_at = record.fetched_at }
    end
    local encoded = json.encode({ records = records })
    local f = io.open(CACHE .. ".tmp", "wb")
    if not f then return end
    local written = f:write(encoded)
    local closed = f:close()
    if written and closed and os.rename(CACHE .. ".tmp", CACHE) then return end
    os.remove(CACHE .. ".tmp")
end

local function quote(value)
    return "'" .. value:gsub("'", "'\\''") .. "'"
end

local function schedule(now)
    local elapsed = (now + IST) % DAY
    local midnight = now - elapsed
    if elapsed < MORNING then return nil, midnight + MORNING end
    if elapsed < EVENING then return midnight + MORNING, midnight + EVENING end
    return midnight + EVENING, midnight + DAY + MORNING
end

function Gold:nextRequest(now)
    local slot, next_slot = schedule(now)
    if not slot then return nil, next_slot - now end
    local today, yesterday = date(now, 0), date(now, -1)
    local record = self.records[today]
    if self.attempts[today] ~= slot and (not record or record.fetched_at < slot or record.fetched_at > now) then
        return today, 0, slot
    end
    if record and not self.records[yesterday] and self.attempts[yesterday] ~= slot then
        return yesterday, 0, slot
    end
    return nil, next_slot - now
end

function Gold:tick()
    self:load()
    local now = os.time()
    local pending = self.pending
    if pending then
        local body = read(pending.path .. ".done")
        if not body and not read(pending.path .. ".fail") and now < pending.deadline then
            return false
        end
        self.pending = nil
        for _, suffix in ipairs({".part", ".done", ".fail"}) do
            os.remove(pending.path .. suffix)
        end
        self.attempts[pending.date] = pending.slot
        local response = decode(body)
        local rates = parse(response, pending.date)
        if rates then
            self.records[pending.date] = { response = response, rates = rates, fetched_at = now }
            self.failed_date = self.failed_date ~= pending.date and self.failed_date or nil
            local today, yesterday = date(now, 0), date(now, -1)
            -- Keep today's comparison and one older fallback if today's request finishes after midnight.
            local latest
            for key in pairs(self.records) do
                if key <= today and (not latest or key > latest) then latest = key end
            end
            for key in pairs(self.records) do
                if key ~= today and key ~= yesterday and key ~= latest then self.records[key] = nil end
            end
            pcall(self.save, self)
        elseif pending.date == date(now, 0) then
            self.failed_date = pending.date
        end
        return true
    end

    local requested, _, slot = self:nextRequest(now)
    if not requested then return false end
    local yesterday = date(now, -1)
    for key in pairs(self.attempts) do
        if key < yesterday then self.attempts[key] = nil end
    end
    local path = os.tmpname()
    if not path then
        self.attempts[requested] = slot
        if requested == date(now, 0) then self.failed_date = requested end
        return true
    end
    os.remove(path)
    self.pending = { path = path, date = requested, deadline = now + 30, slot = slot }
    local part, done, fail = quote(path .. ".part"), quote(path .. ".done"), quote(path .. ".fail")
    local url = PAGE .. "?gr_db_dynamic_content=metal_past_price&date=" .. requested
    -- Use default certificate and hostname verification. Publish complete bodies only.
    os.execute("(curl -q -fsS --proto '=https' --connect-timeout 5 --max-time 20 --max-filesize 16384 "
        .. HEADERS .. quote(url) .. " -o " .. part .. " && mv " .. part .. " " .. done
        .. " || { rm -f " .. part .. "; echo failed > " .. fail .. "; }) </dev/null >/dev/null 2>&1 &")
    return false
end

function Gold:delay()
    if self.pending then return 2 end
    local _, wait = self:nextRequest(os.time())
    return math.max(1, wait)
end

local function change(current, previous)
    if not previous then return nil end
    local difference = current - previous
    if difference == 0 then return "No change" end
    local arrow = difference > 0 and "▲" or "▼"
    return string.format("%s %s (%.2f%%)", arrow, grouped(math.abs(difference)),
        100 * math.abs(difference) / previous)
end

function Gold:display()
    local now = os.time()
    local today, yesterday = date(now, 0), date(now, -1)
    local latest
    for key in pairs(self.records) do
        if key <= today and (not latest or key > latest) then latest = key end
    end
    local record = latest and self.records[latest]
    if not record then
        return { status = self.pending and "Fetching gold rates…" or "Rates unavailable" }
    end
    local comparison = latest == today and self.records[yesterday]
    local slot = schedule(now)
    local stale = self.failed_date == today or record.fetched_at > now
        or (slot and record.fetched_at < slot)
    local dated = latest ~= today
    local status
    if stale then
        status = "Stale · " .. latest
    elseif dated then
        status = "Rates for " .. latest
    elseif not comparison then
        status = "Previous rate unavailable"
    end
    return {
        refreshed_at = record.fetched_at,
        gold22 = "₹" .. grouped(record.rates.gold22),
        gold24 = "₹" .. grouped(record.rates.gold24),
        change22 = comparison and change(record.rates.gold22, comparison.rates.gold22),
        change24 = comparison and change(record.rates.gold24, comparison.rates.gold24),
        status = status,
    }
end

return Gold
