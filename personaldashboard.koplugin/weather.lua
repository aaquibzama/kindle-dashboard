-- Personal Dashboard: background Open-Meteo weather provider.
local json = require("dkjson")
local Provider = {}
Provider.__index = Provider
local SETTINGS = "/mnt/us/koreader/settings/"
local URL = "https://api.open-meteo.com/v1/forecast?latitude=12.97&longitude=77.59&current=temperature_2m,relative_humidity_2m,apparent_temperature,weather_code&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max,weather_code&timezone=Asia%2FKolkata&forecast_days=2"
local INTERVAL = 4 * 3600
local codes = {
    [0]="Clear", [1]="Mainly clear", [2]="Partly cloudy", [3]="Overcast",
    [45]="Fog", [48]="Rime fog", [51]="Light drizzle", [53]="Drizzle", [55]="Heavy drizzle",
    [56]="Freezing drizzle", [57]="Freezing drizzle", [61]="Light rain", [63]="Rain", [65]="Heavy rain",
    [66]="Freezing rain", [67]="Freezing rain", [71]="Light snow", [73]="Snow", [75]="Heavy snow",
    [77]="Snow grains", [80]="Light showers", [81]="Showers", [82]="Heavy showers",
    [85]="Snow showers", [86]="Snow showers", [95]="Thunderstorm", [96]="Thunderstorm / hail", [97]="Heavy thunderstorm", [99]="Thunderstorm / hail",
}

local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read(131073)
    f:close()
    if not data or #data > 131072 then return nil end
    return data
end
local function decode(raw)
    if not raw then return nil end
    local ok, data = pcall(json.decode, raw)
    if ok and type(data) == "table" then return data end
end
local function valid(d)
    if type(d) ~= "table" or type(d.current) ~= "table" or type(d.daily) ~= "table" then return false end
    local c, day = d.current, d.daily
    if type(c.time) ~= "string" then return false end
    for _, k in ipairs({"temperature_2m", "relative_humidity_2m", "apparent_temperature", "weather_code"}) do
        if type(c[k]) ~= "number" then return false end
    end
    for _, k in ipairs({"temperature_2m_max", "temperature_2m_min", "precipitation_probability_max"}) do
        if type(day[k]) ~= "table" or type(day[k][1]) ~= "number" then return false end
    end
    return true
end
local function save(cache, data, timestamp)
    local f = io.open(cache .. ".tmp", "wb")
    if not f then return end
    local ok = f:write(json.encode({fetched_at=timestamp, data=data}))
    local closed = f:close()
    if ok and closed then os.rename(cache .. ".tmp", cache) else os.remove(cache .. ".tmp") end
end
local function quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end
function Provider:load()
    if self.loaded then return end
    self.loaded = true
    local cache = decode(read(self.cache))
    if cache and self.valid(cache.data) and type(cache.fetched_at) == "number" then
        self.data, self.fetched_at = cache.data, cache.fetched_at
        if self.fetched_at <= os.time() and (not self.cache_ready or self.cache_ready(cache.data)) then
            self.next_attempt = self.fetched_at + INTERVAL
        end
    end
end
function Provider:finish(success)
    local p = self.pending
    if p then
        os.remove(p .. ".part")
        os.remove(p .. ".done")
        os.remove(p .. ".fail")
    end
    self.pending = nil
    self.failed = not success
    self.next_attempt = os.time() + INTERVAL
end
function Provider:tick()
    Provider.load(self)
    local now = os.time()
    if self.pending then
        local raw = read(self.pending .. ".done")
        if raw then
            local data = decode(raw)
            if self.valid(data) then
                self.data, self.fetched_at = data, now
                self:finish(true)
                pcall(save, self.cache, data, now)
            else
                self:finish(false)
            end
            return true
        end
        if read(self.pending .. ".fail") or now >= self.deadline then
            self:finish(false)
            return true
        end
        return false
    end
    if now < self.next_attempt then return false end
    local p = os.tmpname()
    if not p then self.next_attempt = now + INTERVAL; self.failed = true; return true end
    os.remove(p)
    self.pending, self.deadline = p, now + 30
    -- curl -q ignores curlrc. Default TLS trust configuration was tested on the Kindle.
    -- No redirects, insecure mode, or interpolated user input. Child runs outside UI loop.
    local part, done, fail = quote(p..".part"), quote(p..".done"), quote(p..".fail")
    local cmd = "(curl -q -fsS --proto '=https' --connect-timeout 5 --max-time 20 --max-filesize 131072 "
        .. quote(self.url) .. " -o " .. part .. " && mv " .. part .. " " .. done
        .. " || { rm -f " .. part .. "; echo failed > " .. fail .. "; }) </dev/null >/dev/null 2>&1 &"
    os.execute(cmd)
    return false
end
function Provider:delay()
    if self.pending then return 2 end
    return math.max(1, math.min(INTERVAL, self.next_attempt - os.time()))
end
local W = setmetatable({
    url = URL,
    cache = SETTINGS .. "personaldashboard-weather.json",
    valid = valid,
    cache_ready = function(data) return type(data.daily.weather_code) == "table" end,
    next_attempt = 0,
}, Provider)
local air = setmetatable({
    url = "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=12.97&longitude=77.59&current=us_aqi&timezone=Asia%2FKolkata",
    cache = SETTINGS .. "personaldashboard-air-quality.json",
    valid = function(data)
        local current = data.current
        return type(current) == "table" and type(current.us_aqi) == "number"
            and current.us_aqi >= 0 and current.us_aqi < math.huge
    end,
    next_attempt = 0,
}, Provider)

function W:load()
    Provider.load(self)
    air:load()
end

function W:tick()
    local weather_changed = Provider.tick(self)
    local air_changed = air:tick()
    return weather_changed or air_changed
end

function W:delay()
    return math.min(Provider.delay(self), air:delay())
end

local function iconForCode(code)
    if code == 0 or code == 1 then return "sun" end
    if code == 2 then return "partly_cloudy" end
    if code == 3 then return "cloud" end
    if code == 45 or code == 48 then return "fog" end
    if code >= 95 and code <= 99 then return "storm" end
    if (code >= 71 and code <= 77) or code == 85 or code == 86 then return "snow" end
    if codes[code] then return "rain" end
end

function W:display()
    local now = os.time()
    local aqi, air_cached = "AQI —", false
    if air.data then
        air_cached = air.failed or now - air.fetched_at > INTERVAL or now < air.fetched_at
        aqi = string.format("AQI %.0f%s", air.data.current.us_aqi, air_cached and "*" or "")
    end
    if not self.data then
        return {
            aqi = aqi,
            air_cached = air_cached,
            status = self.pending and "Fetching weather..." or "Weather unavailable",
        }
    end

    local c, d = self.data.current, self.data.daily
    local age = now - self.fetched_at
    local stale = self.failed or age > INTERVAL or age < 0
    local tomorrow
    -- Open-Meteo's daily dates use Bengaluru local time regardless of Kindle settings.
    local tomorrow_date = os.date("!%Y-%m-%d", now + 19800 + 86400)
    if type(d.time) == "table" and type(d.weather_code) == "table" then
        for i, date in ipairs(d.time) do
            if date == tomorrow_date and type(d.temperature_2m_max[i]) == "number"
                    and type(d.temperature_2m_min[i]) == "number" then
                tomorrow = string.format("%s · %.0f° / %.0f°", codes[d.weather_code[i]] or "Unknown",
                    d.temperature_2m_max[i], d.temperature_2m_min[i])
                break
            end
        end
    end

    return {
        temperature = string.format("%.1f°C", c.temperature_2m),
        condition = codes[c.weather_code] or "Unknown",
        icon = iconForCode(c.weather_code),
        aqi = aqi,
        air_cached = air_cached,
        high = string.format("▲ %.0f°", d.temperature_2m_max[1]),
        low = string.format("▼ %.0f°", d.temperature_2m_min[1]),
        feels = string.format("Feels %.0f°", c.apparent_temperature),
        humidity = string.format("%.0f%%", c.relative_humidity_2m),
        rain = string.format("Rain %.0f%%", d.precipitation_probability_max[1]),
        tomorrow = tomorrow,
        refreshed_at = self.fetched_at,
        status = stale and "Cached weather" or nil,
    }
end
return W
