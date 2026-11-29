local widget = {}
function widget:extend(fields)
    fields.ges_events = {}
    return setmetatable(fields, { __index = self })
end
function widget:new(fields)
    fields.ges_events = {}
    setmetatable(fields, { __index = self })
    if fields.init then fields:init() end
    return fields
end
function widget:free() end

function widget:paintTo() end

local rotation = 0
local screen = {
    DEVICE_ROTATED_CLOCKWISE = 1,
    getRotationMode = function() return rotation end,
    setRotationMode = function(_, mode) rotation = mode end,
    getWidth = function() return rotation % 2 == 0 and 600 or 800 end,
    getHeight = function() return rotation % 2 == 0 and 800 or 600 end,
    getSize = function(self) return { w = self:getWidth(), h = self:getHeight() } end,
}
local battery_level, battery_checks = 75, 0
local power = {
    getCapacity = function() battery_checks = battery_checks + 1; return battery_level end,
    isCharging = function() return false end,
}
local timers, shown, dirty = {}, 0, {}
local manager = {
    show = function() shown = shown + 1 end,
    close = function(_, widget) widget:onCloseWidget() end,
    setDirty = function(_, _, mode, region) dirty[#dirty + 1] = { mode, region } end,
    unschedule = function(_, fn) timers[fn] = nil end,
    scheduleIn = function(_, delay, fn)
        assert(timers[fn] == nil)
        timers[fn] = delay
    end,
}
local share = { pause_auto_suspend = false }
local connected = true
local weather_changed, gold_changed = false, false
local weather_time, gold_time = 10000, 10000
local modules = {
    gettext = function(s) return s end,
    ["ffi/blitbuffer"] = { COLOR_BLACK = 0, COLOR_WHITE = 255 },
    device = {
        screen = screen,
        getPowerDevice = function() return power end,
        isKindle = function() return true end,
    },
    ["ui/network/manager"] = { isConnected = function() return connected end },
    ["ui/font"] = { getFace = function(_, _, size) return size end },
    ["ui/uimanager"] = manager,
    ["ui/widget/textwidget"] = {
        new = function(_, fields)
            function fields:getSize() return { w = #self.text * 10, h = 21 } end
            function fields:paintTo() end
            return fields
        end,
    },
    dispatcher = { registerAction = function() end },
    pluginshare = share,
}
local commands = {}
local original_require, original_dofile = require, dofile
local original_date, original_time, original_execute, original_popen = os.date, os.time, os.execute, io.popen
require = function(name) return modules[name] or widget end
dofile = function(path)
    if path:match("/gold%.lua$") then
        return {
            load = function() end,
            display = function() return { gold22 = "₹11,720", gold24 = "₹12,786",
                change22 = "▲ 20 (0.17%)", refreshed_at = gold_time } end,
            tick = function() return gold_changed end,
            delay = function() return 10800 end,
        }
    end
    return {
        load = function() end,
        display = function()
            return { temperature = "20.2°C", condition = "Overcast", icon = "cloud",
                high = "▲ 28°", low = "▼ 20°", feels = "Feels 22°",
                humidity = "89%", rain = "Rain 2%", aqi = "AQI 68",
                tomorrow = "Partly cloudy · 27° / 19°", refreshed_at = weather_time }
        end,
        tick = function() return weather_changed end,
        delay = function() return 300 end,
    }
end
local hour = "00"
local fixture_date = os.time{ year = 2026, month = 11, day = 28, hour = 12 }
os.time = function(date) return date and original_time(date) or fixture_date end
os.date = function(format, timestamp)
    return ({ ["%S"] = "59", ["%H"] = hour, ["%M"] = "07", ["!%A, %d %B %Y"] = "Saturday, 28 November 2026", ["%H:%M"] = "23:15" })[format] or original_date(format, timestamp or fixture_date)
end
os.execute = function(command) commands[#commands + 1] = command end
local screensaver = "0"
io.popen = function()
    return { read = function() return screensaver end, close = function() end }
end

local plugin = original_dofile("personaldashboard.koplugin/main.lua")
plugin:onShowPersonalDashboard()
local view = assert(plugin.dashboard)
assert(rotation == 1 and view.dimen.w == 800 and view.dimen.h == 600)
assert(view.ges_events.HoldClose[1].range.w == 800)
assert(view.ges_events.HoldClose[1].ges == "hold")
assert(view:onIgnoreTap() and plugin.dashboard == view)
assert(view[1][1].text == "75%")
local rectangles, circles = {}, 0
view[1]:paintTo({ paintRect = function(_, x, y, w, h)
    rectangles[#rectangles + 1] = { x, y, w, h }
end, paintCircle = function() circles = circles + 1 end }, 0, 0)
assert(rectangles[1][3] == 800 and rectangles[1][4] == 600)
assert(rectangles[2][1] > 700 and rectangles[2][4] == 28)
local labels, bold_labels = {}, {}
for i, label in ipairs(view[1]) do
    labels[label.text] = view[1].positions[i]
    bold_labels[label.text] = label.bold
end
assert(labels["22KT"].x == 18 and labels["24KT"].x == 193)
assert(labels["Review monthly budget"] == nil)
assert(labels["₹11,720"] and labels["₹12,786"] and labels["▲ 20 (0.17%)"])
assert(labels["October 2026"] and labels["November 2026"] and labels["December 2026"])
assert(bold_labels["November 2026"] and not labels["Return to today"])
assert(labels.MON and labels.SUN and not labels.Mo and not labels.Su)
local today_highlighted = false
for _, label in ipairs(view[1]) do
    if label.text == "28" and label.fgcolor == 255 then today_highlighted = true end
end
assert(today_highlighted and view[1].today_marker.radius == 17)
assert(labels.BENGALURU.x < 400)
assert(circles > 0 and view[1].weather_icon.kind == "cloud")
assert(labels["20.2°C"].x > view[1].weather_icon.x)
assert(labels["▲ 28°"].y < labels["▼ 20°"].y)
assert(labels["▼ 20°"].y < labels["Rain 2%"].y)
assert(labels["Rain 2%"].y < labels["AQI 68"].y)
assert(labels["89%"].y == labels["AQI 68"].y)
local metrics_spacing = labels["▼ 20°"].y - labels["▲ 28°"].y
assert(math.abs(labels["Rain 2%"].y - labels["▼ 20°"].y - metrics_spacing) <= 1)
assert(math.abs(labels["AQI 68"].y - labels["Rain 2%"].y - metrics_spacing) <= 1)
assert(labels["89%"].x > view[1].weather_icon.x)
assert(labels["AQI 68"].x + #"AQI 68" * 10 == labels["Rain 2%"].x + #"Rain 2%" * 10)
assert(labels["Feels 22°"] == nil and labels.TOMORROW == nil)
assert(labels["12:07"])
assert(labels.AM.y > labels["12:07"].y and labels.AM.y < 218)
assert(bold_labels["Saturday, 28 November 2026"])
assert(view[1].wifi_scale and not labels.WiFi)
assert(labels["Weather: 23:15 |"].x == 18 and labels["Gold: 23:15"])
assert(labels["Hold to exit"].x > 600)
assert(labels["Tap anywhere to exit"] == nil)
assert(not labels["Open-Meteo / Copernicus CAMS"])
local function has_rect(x, y, w, h)
    for _, rect in ipairs(rectangles) do
        if rect[1] == x and rect[2] == y and rect[3] == w and rect[4] == h then return true end
    end
end
assert(has_rect(0, 0, 800, 4) and has_rect(0, 596, 800, 4))
assert(has_rect(0, 4, 4, 592) and has_rect(796, 4, 4, 592))
plugin:onShowPersonalDashboard()
assert(shown == 1 and plugin.dashboard == view)
assert(view:onIgnoreTap(nil, { pos = { x = 735, y = 63 } }))
assert(view.month_offset == 1)
local months = {}
for _, label in ipairs(view[1]) do months[label.text] = true end
assert(months["November 2026"] and months["December 2026"] and months["January 2027"])
assert(months["Return to today"])
assert(view:onIgnoreTap(nil, { pos = { x = 410, y = 90 } }))
assert(view.month_offset == 0)
assert(view:onIgnoreTap(nil, { pos = { x = 410, y = 90 } }))
assert(view.month_offset == -1)
assert(view:onIgnoreTap(nil, { pos = { x = 582, y = 568 } }))
assert(view.month_offset == 0 and #view[1].month_buttons == 4)

local function tap(x, y)
    assert(view:onIgnoreTap(nil, { pos = { x = x, y = y } }))
end
tap(690, 430) -- December preview
assert(view.month_offset == 1)
tap(690, 512) -- January preview
assert(view.month_offset == 2)
tap(460, 377) -- December preview, in its heading
assert(view.month_offset == 1)
tap(582, 568)
assert(view.month_offset == 0)
tap(588, 430) -- Gap between the previews
assert(view.month_offset == 0)

local function checkCalendar(year, month, day_count, week_count)
    fixture_date = original_time{ year = year, month = month, day = day_count, hour = 12 }
    view.clock_time = fixture_date
    view:buildLayout()
    local main_days, row_y, last_day, mini_days = 0, {}, nil, 0
    for i, label in ipairs(view[1]) do
        local pos = view[1].positions[i]
        if label.face == 22 and tonumber(label.text) then
            main_days = main_days + 1
            row_y[pos.y] = true
            last_day = tonumber(label.text)
        elseif label.face == 18 and tonumber(label.text) then
            mini_days = mini_days + 1
            assert(pos.y > 365 and pos.y + label:getSize().h < 555)
        end
    end
    local rows = 0
    for _ in pairs(row_y) do rows = rows + 1 end
    assert(main_days == day_count and last_day == day_count and rows == week_count)
    assert(mini_days >= 56)
    assert(view[1].today_marker.radius == 17)
end
checkCalendar(2027, 2, 28, 4)
checkCalendar(2024, 2, 29, 5)
checkCalendar(2026, 8, 31, 6)
fixture_date = original_time{ year = 2026, month = 11, day = 28, hour = 12 }
view.clock_time = fixture_date
view:buildLayout()

assert(timers[view.refresh_callback] == 1)
assert(timers[view.weather_callback] == 1)
assert(share.pause_auto_suspend and share.keepalive)
assert(commands[1]:match("preventScreenSaver 1$"))

local function expectRegions(names)
    assert(#dirty == #names)
    for i, name in ipairs(names) do
        assert(dirty[i][1] == "ui" and dirty[i][2] == view[1].refresh_regions[name])
    end
    dirty = {}
end

dirty = {}
for _ = 1, 14 do
    fixture_date = fixture_date + 60
    view.refresh_callback()
    expectRegions({"clock"})
end
assert(battery_checks == 1)
fixture_date = fixture_date + 60
battery_level = 74
view.refresh_callback()
expectRegions({"clock", "battery"})
assert(battery_checks == 2 and view[1][1].text == "74%")
weather_changed, weather_time = true, weather_time + 14400
view.weather_callback()
expectRegions({"weather", "weather_time"})
weather_changed = false
gold_changed, gold_time = true, gold_time + 43200
view.weather_callback()
expectRegions({"gold", "gold_time"})
gold_changed = false

local midnight = (math.floor((fixture_date + 19800) / 86400) + 1) * 86400 - 19800
fixture_date = midnight - 60
view.refresh_callback()
expectRegions({"clock"})
fixture_date = midnight
view.refresh_callback()
assert(#dirty == 1 and dirty[1][1] == "full" and not dirty[1][2])
dirty = {}
fixture_date = midnight + 60
view.refresh_callback()
expectRegions({"clock"})


view:onSuspend()
view.refresh_callback()
view.weather_callback()
assert(next(timers) == nil)
view:onResume()
assert(timers[view.refresh_callback] == 1)
assert(timers[view.weather_callback] == 300)
view:onResume()
assert(view:onHoldClose())
view.refresh_callback()
view.weather_callback()
assert(next(timers) == nil and plugin.dashboard == nil)
assert(rotation == 0)
assert(share.pause_auto_suspend == false and share.keepalive == nil)
assert(commands[2]:match("preventScreenSaver 0$"))
view:onCloseWidget()
assert(#commands == 2)

screensaver = "1"
hour = "13"
rotation = 3
connected = false
plugin:onShowPersonalDashboard()
assert(shown == 2)
assert(plugin.dashboard[1][3].text == "1:07")
assert(plugin.dashboard[1][4].text == "PM")
assert(not plugin.dashboard[1].wifi_scale)
for _, label in ipairs(plugin.dashboard[1]) do
    assert(label.text ~= "WiFi")
end
assert(rotation == 3)
plugin.dashboard:onCloseWidget()
assert(rotation == 3)
assert(#commands == 2)

require, dofile = original_require, original_dofile
os.date, os.time, os.execute, io.popen = original_date, original_time, original_execute, original_popen
print("Dashboard lifecycle checks passed")
