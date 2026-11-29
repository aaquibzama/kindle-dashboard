package.preload.dkjson = function()
    return { decode = function(raw)
        if raw == "AQI fixture" then return { current = { us_aqi = 68 } } end
    end }
end

local weather = dofile("personaldashboard.koplugin/weather.lua")
weather.data = {
    current = {
        time = "2026-11-28T22:30",
        temperature_2m = 20.5,
        relative_humidity_2m = 89,
        apparent_temperature = 22,
        weather_code = 3,
    },
    daily = {
        temperature_2m_max = { 28 },
        temperature_2m_min = { 20 },
        precipitation_probability_max = { 2 },
    },
}

local original_time = os.time
local now = 10000
os.time = function() return now end
weather.fetched_at = now
weather:finish(true)
assert(weather:delay() == 1)
local display = weather:display()
assert(display.temperature == "20.5°C" and display.condition == "Overcast")
assert(display.icon == "cloud" and display.rain == "Rain 2%")
assert(display.high == "▲ 28°" and display.low == "▼ 20°")
assert(display.feels == "Feels 22°" and display.humidity == "89%")
assert(display.refreshed_at == now and display.aqi == "AQI —")
assert(display.status == nil and display.tomorrow == nil)

local daily = weather.data.daily
daily.time = { "1970-01-01", "1970-01-02" }
daily.weather_code = { 3, 2 }
daily.temperature_2m_max[2], daily.temperature_2m_min[2] = 27, 19
assert(weather:display().tomorrow == "Partly cloudy · 27° / 19°")

local icons = { [0] = "sun", [2] = "partly_cloudy", [45] = "fog", [63] = "rain",
    [71] = "snow", [97] = "storm" }
for code, icon in pairs(icons) do
    weather.data.current.weather_code = code
    assert(weather:display().icon == icon)
end
weather.data.current.weather_code = 100
assert(weather:display().icon == nil)
now = now + 14401
assert(weather:display().status == "Cached weather")
now = now + 86400
assert(weather:display().tomorrow == nil)

local original_execute, original_tmpname, original_open = os.execute, os.tmpname, io.open
local original_remove = os.remove
local completed = false
os.tmpname = function() return "/tmp/personaldashboard-aqi-fixture" end
os.remove = function() end
os.execute = function(command)
    assert(command:find("current=us_aqi", 1, true))
end
io.open = function(path)
    if completed and path == "/tmp/personaldashboard-aqi-fixture.done" then
        return { read = function() return "AQI fixture" end, close = function() end }
    end
end
weather:finish(true)
assert(not weather:tick() and weather:delay() == 2)
completed = true
assert(weather:tick() and weather:delay() == 14400)
assert(weather:display().aqi == "AQI 68")
weather:finish(false)
assert(weather:delay() == 14400)
now = now + 14401
assert(weather:display().aqi == "AQI 68*" and weather:display().air_cached)
os.execute, os.tmpname, io.open, os.remove = original_execute, original_tmpname, original_open, original_remove
os.time = original_time
print("Dashboard weather checks passed")
