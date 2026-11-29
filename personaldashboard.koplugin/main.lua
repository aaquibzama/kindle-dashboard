-- Personal Dashboard
-- Based on digitalclock.koplugin by DucNg
-- Retains the upstream GPL license.

local _ = require("gettext")
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local Dispatcher = require("dispatcher")
local PluginShare = require("pluginshare")
local InputContainer = require("ui/widget/container/inputcontainer")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local TextWidget = require("ui/widget/textwidget")

local Weather = dofile("/mnt/us/koreader/plugins/personaldashboard.koplugin/weather.lua")
local Gold = dofile("/mnt/us/koreader/plugins/personaldashboard.koplugin/gold.lua")
local Screen = Device.screen
local BATTERY_INTERVAL = 15 * 60
local IST_OFFSET = 19800

local DashboardView = InputContainer:extend{ covers_fullscreen = true }

local DashboardLayout = WidgetContainer:extend{}

local function paintWeatherIcon(bb, kind, x, y, unit)
    local black, white = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
    local function dot(cx, cy, radius, color)
        bb:paintCircle(x + cx * unit, y + cy * unit, radius * unit, color)
    end
    local function bar(left, top, width, height, color)
        bb:paintRect(x + left * unit, y + top * unit, width * unit, height * unit, color)
    end

    if kind == "sun" or kind == "partly_cloudy" then
        dot(13, 12, 7, black)
        dot(13, 12, 5, white)
        dot(13, 2, 1, black)
        dot(3, 12, 1, black)
        dot(23, 12, 1, black)
        dot(13, 22, 1, black)
        if kind == "sun" then return end
    end

    -- Draw the outline first, then fill the overlapping lobes to join them.
    dot(8, 18, 6, black)
    dot(16, 13, 8, black)
    dot(26, 17, 7, black)
    bar(8, 17, 18, 7, black)
    dot(8, 18, 4, white)
    dot(16, 13, 6, white)
    dot(26, 17, 5, white)
    bar(8, 17, 18, 5, white)

    if kind == "fog" then
        bar(6, 27, 22, 1, black)
        bar(10, 31, 15, 1, black)
    elseif kind == "snow" then
        dot(9, 29, 1, black)
        dot(17, 31, 1, black)
        dot(25, 28, 1, black)
    elseif kind == "storm" then
        bar(17, 24, 2, 4, black)
        bar(15, 28, 4, 2, black)
        bar(15, 30, 2, 4, black)
    elseif kind == "rain" then
        bar(8, 26, 1, 4, black)
        bar(16, 28, 1, 4, black)
        bar(24, 26, 1, 4, black)
    end
end

local WIFI_ICON = {
    "......#######......",
    "...#############...",
    ".#####.......#####.",
    "###.............###",
    ".#....#######....#.",
    "....###########....",
    "...###.......###...",
    "....#...###...#....",
    ".......#####.......",
    "......##...##......",
    "...................",
    "........###........",
    "........###........",
}

function DashboardLayout:paintTo(bb, x, y)
    bb:paintRect(x, y, self.dimen.w, self.dimen.h, Blitbuffer.COLOR_WHITE)
    local label = self[1]
    local size = label:getSize()
    local width = size.w + 14
    local height = math.floor((size.h + 8) * 0.95 + 0.5)
    local left = x + self.battery_right - width
    local top = y + self.battery_top + math.floor((size.h + 8 - height) / 2)
    local black, white = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
    bb:paintRect(left, top, width, height, black)
    bb:paintRect(left + 2, top + 2, width - 4, height - 4, white)
    bb:paintRect(left + width, top + math.floor((height - 10) / 2), 5, 10, black)
    label:paintTo(bb, left + 7, top + math.floor((height - size.h) / 2))
    if self.wifi_scale then
        local scale = self.wifi_scale
        local icon_left = left - math.floor(31 * scale + 0.5)
        local icon_top = top + math.floor((height - #WIFI_ICON * scale) / 2)
        for row, pixels in ipairs(WIFI_ICON) do
            local y1 = math.floor((row - 1) * scale + 0.5)
            local y2 = math.floor(row * scale + 0.5)
            if y2 > y1 then
                for first, last in pixels:gmatch("()#+()") do
                    local x1 = math.floor((first - 1) * scale + 0.5)
                    local x2 = math.floor((last - 1) * scale + 0.5)
                    if x2 > x1 then bb:paintRect(icon_left + x1, icon_top + y1, x2 - x1, y2 - y1, black) end
                end
            end
        end
    end

    local border = self.border
    local w, h = self.dimen.w, self.dimen.h
    bb:paintRect(x, y, w, border, black)
    bb:paintRect(x, y + h - border, w, border, black)
    bb:paintRect(x, y + border, border, h - 2 * border, black)
    bb:paintRect(x + w - border, y + border, border, h - 2 * border, black)

    if self.weather_icon then
        local icon = self.weather_icon
        paintWeatherIcon(bb, icon.kind, x + icon.x, y + icon.y, icon.unit)
    end
    for _, rule in ipairs(self.rules) do
        bb:paintRect(x + rule.x, y + rule.y, rule.w, rule.h, black)
        if rule.outline then
            bb:paintRect(x + rule.x + 1, y + rule.y + 1, rule.w - 2, rule.h - 2, white)
        end
    end
    if self.today_marker then
        local marker = self.today_marker
        bb:paintCircle(x + marker.x, y + marker.y, marker.radius, black)
    end
    for i = 2, #self do
        local position = self.positions[i]
        self[i]:paintTo(bb, x + position.x, y + position.y)
    end
end

function DashboardView:init()
    self.dimen = Screen:getSize()
    self.active = true


    local screen_range = Geom:new{
        x = 0, y = 0, w = self.dimen.w, h = self.dimen.h,
    }
    self.ges_events.HoldClose = {
        GestureRange:new{
            ges = "hold",
            range = screen_range,
        },
    }
    self.ges_events.IgnoreTap = {
        GestureRange:new{
            ges = "tap",
            range = screen_range,
        },
    }

    Weather:load()
    Gold:load()
    self.clock_time = os.time()
    self.ist_day = math.floor((self.clock_time + IST_OFFSET) / 86400)
    self.battery_text = self:getBatteryText()
    self.wifi_connected = NetworkMgr:isConnected()
    self.next_battery_check = self.clock_time + BATTERY_INTERVAL
    self.weather = Weather:display()
    self.gold = Gold:display()
    self:buildLayout()
end

function DashboardView:getBatteryText()
    local powerd = Device:getPowerDevice()
    local level = powerd:getCapacity()
    local charging = powerd:isCharging()

    return string.format(
        "%d%%%s",
        level,
        charging and " +" or ""
    )
end

function DashboardView:buildLayout()
    if self[1] then
        self[1]:free()
    end

    local scale = math.min(self.dimen.w / 800, self.dimen.h / 600)
    local function px(value)
        return math.floor(value * scale + 0.5)
    end

    local border = math.max(1, px(4))
    local x_scale = (self.dimen.w - 2 * border) / 768
    local y_scale = (self.dimen.h - 2 * border) / 580
    local function screenX(value)
        return border + math.floor((value - 16) * x_scale + 0.5)
    end
    local function screenY(value)
        return border + math.floor((value - 10) * y_scale + 0.5)
    end

    local function text(value, size, width, color, bold)
        return TextWidget:new{
            text = value,
            face = Font:getFace("cfont", px(size)),
            max_width = width,
            fgcolor = color or Blitbuffer.COLOR_BLACK,
            bold = bold or false,
        }
    end

    local layout = DashboardLayout:new{
        dimen = self.dimen,
        positions = {},
        rules = {},
        border = border,
        battery_right = screenX(770),
        battery_top = screenY(16),
        wifi_scale = self.wifi_connected and scale or nil,
        text(self.battery_text, 18, px(100)),
    }
    local function place(value, size, x, y, width, align, color, bold)
        if not value or value == "" then return end
        local available = screenX(x + width) - screenX(x)
        local label = text(value, size, available, color, bold)
        table.insert(layout, label)
        local left = screenX(x)
        if align == "center" then
            left = left + math.floor((available - label:getSize().w) / 2)
        elseif align == "right" then
            left = left + available - label:getSize().w
        end
        local position = { x = left, y = screenY(y) }
        layout.positions[#layout] = position
        return label, position
    end
    local function rule(x, y, w, h, outline)
        table.insert(layout.rules, {
            x = screenX(x), y = screenY(y),
            w = math.max(1, screenX(x + w) - screenX(x)),
            h = math.max(1, screenY(y + h) - screenY(y)),
            outline = outline,
        })
    end

    local now = self.clock_time
    local date_time = now + IST_OFFSET
    local hour = tonumber(os.date("%H", now))
    place(os.date("!%A, %d %B %Y", date_time), 22, 30, 20, 550, nil, nil, true)
    rule(30, 56, 740, 1)
    rule(377, 72, 1, 462)
    rule(30, 206, 330, 1)
    rule(30, 375, 330, 1)
    rule(394, 363, 376, 1)
    rule(30, 550, 740, 1)

    local clock = string.format("%d:%s", (hour - 1) % 12 + 1, os.date("%M", now))
    place(clock, 94, 30, 66, 330, "center")
    place(hour < 12 and "AM" or "PM", 15, 30, 174, 330, "center")

    local weather = self.weather
    local metrics_top, metrics_step = 246, 30
    local humidity_y = metrics_top + 3 * metrics_step
    local function metric(value, row)
        place(value, 19, 267, metrics_top + row * metrics_step, 93, "right")
    end
    place("BENGALURU", 17, 30, 220, 330)
    if weather.temperature then
        if weather.icon then
            layout.weather_icon = { kind = weather.icon, x = screenX(36), y = screenY(247), unit = math.max(1, px(2)) }
        end
        place(weather.temperature, 44, 120, 239, 240)
        place(weather.condition, 18, 122, 292, 238)
        metric(weather.high, 0)
        metric(weather.low, 1)
        metric(weather.rain, 2)

        local humidity, position = place(weather.humidity, 23, 30, humidity_y, 237)
        -- Center the droplet and percentage as one group below the main readout.
        local left = 146 - (26 + humidity:getSize().w / x_scale) / 2
        position.x = screenX(left + 26)
        local outline = {
            "......##......",
            "......##......",
            ".....####.....",
            ".....#..#.....",
            "....##..##....",
            "....##..##....",
            "...##....##...",
            "...##....##...",
            "..##......##..",
            "..##......##..",
            ".##........##.",
            ".##........##.",
            "##..........##",
            "##..........##",
            "##..........##",
            "##..........##",
            ".##........##.",
            ".##........##.",
            "..###....###..",
            "...########...",
            ".....####.....",
        }
        for row, pixels in ipairs(outline) do
            for first, last in pixels:gmatch("()#+()") do
                rule(left + first - 1, humidity_y + row, last - first, 1)
            end
        end
    else
        place(weather.status, 18, 30, 267, 330)
    end

    metric(weather.aqi, 3)

    local gold = self.gold
    place("Gold rates", 17, 30, 392, 165)
    place("INR per gram", 14, 195, 394, 165, "right")
    place("22KT", 15, 30, 431, 145)
    place("24KT", 15, 199, 431, 145)
    place(gold.gold22 or "—", 28, 30, 450, 155)
    place(gold.gold24 or "—", 28, 199, 450, 155)
    place(gold.change22, 14, 30, 489, 155)
    place(gold.change24, 14, 199, 489, 155)
    place(gold.status, 13, 30, 520, 330)

    local today = os.date("!*t", date_time)
    local function monthDate(offset, day)
        -- Noon avoids time changes around midnight when normalizing month offsets.
        return os.time{ year = today.year, month = today.month + offset, day = day, hour = 12 }
    end

    local function calendar(offset, left, top, width, compact)
        local first = monthDate(offset, 1)
        local first_day = os.date("*t", first)
        local last_day = os.date("*t", monthDate(offset + 1, 0)).day
        local weekday_offset = (first_day.wday + 5) % 7
        local row_height = compact and 23 or 35
        local cell_width = width / 7
        local day_size = compact and 18 or 22
        place(os.date("%B %Y", first), compact and 17 or 25, left, top, width, "center", nil, true)
        local days_y = top + (compact and 30 or 73)
        if not compact then
            local weekdays = {"MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"}
            for column, name in ipairs(weekdays) do
                place(name, 15, left + (column - 1) * cell_width, top + 43, cell_width, "center")
            end
        end
        for day = 1, last_day do
            local index = weekday_offset + day - 1
            local x = left + (index % 7) * cell_width
            local y = days_y + math.floor(index / 7) * row_height
            local current = first_day.year == today.year and first_day.month == today.month and day == today.day
            local label, position = place(tostring(day), day_size, x, y, cell_width, "center",
                current and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK)
            local height = label:getSize().h
            local center_y = screenY(y + row_height / 2)
            position.y = center_y - math.floor(height / 2)
            if current then
                layout.today_marker = {
                    x = screenX(x + cell_width / 2),
                    y = center_y,
                    radius = math.max(1, px(compact and 12 or 17)),
                }
            end
        end
    end

    local month_offset = self.month_offset or 0
    calendar(month_offset, 394, 73, 376, false)
    layout.month_buttons = {}
    local function monthTarget(left, top, width, height, offset)
        local x, y = screenX(left), screenY(top)
        table.insert(layout.month_buttons, {
            x = x, y = y,
            w = screenX(left + width) - x,
            h = screenY(top + height) - y, offset = offset,
        })
    end
    for _, mini in ipairs({ { x = 394, offset = -1 }, { x = 586, offset = 1 } }) do
        calendar(month_offset + mini.offset, mini.x, 370, 184, true)
        monthTarget(mini.x, 370, 184, 174, mini.offset)
    end

    local function button(left, top, width, height, offset)
        rule(left, top, width, height, true)
        local padding = offset and 11 or 0
        monthTarget(left - padding, top - padding, width + 2 * padding, height + 2 * padding, offset)
    end
    for _, direction in ipairs({ -1, 1 }) do
        local left = direction < 0 and 394 or 734
        button(left, 72, 36, 36, direction)
        -- Draw both arms around the center of the square, independent of font metrics.
        for step = -3, 3 do
            local tip = left + 18 + direction * (3 - 2 * math.abs(step))
            rule(tip - 1, 89 + 2 * step, 3, 2)
        end
    end

    if month_offset ~= 0 then
        button(512, 554, 140, 28)
        local today_label, today_position = place("Return to today", 15, 512, 554, 140, "center")
        today_position.y = math.floor((screenY(554) + screenY(582) - today_label:getSize().h) / 2)
    end

    local refreshed = weather.refreshed_at and os.date("%H:%M", weather.refreshed_at) or "--:--"
    local gold_refreshed = gold.refreshed_at and os.date("%H:%M", gold.refreshed_at) or "--:--"
    local cached = weather.status == "Cached weather"
    place("Weather: " .. refreshed .. (cached and "*" or "") .. " |", 13, 30, 560, 99)
    place("Gold: " .. gold_refreshed, 13, 132, 560, 88)
    local cache_status = cached and (weather.air_cached and "*cached weather and AQI" or "*cached weather")
        or (weather.air_cached and "*cached AQI" or nil)
    place(cache_status, 13, 223, 560, 280)
    place("Hold to exit", 13, 560, 560, 210, "right")

    local function region(left, top, right, bottom)
        local x, y = screenX(left), screenY(top)
        return Geom:new{ x = x, y = y, w = screenX(right) - x, h = screenY(bottom) - y }
    end
    layout.refresh_regions = {
        clock = region(30, 57, 370, 206),
        weather = region(30, 207, 370, 375),
        gold = region(30, 376, 370, 548),
        battery = region(575, 10, 780, 55),
        weather_time = region(30, 551, 131, 587),
        gold_time = region(132, 551, 221, 587),
        cache_status = region(223, 551, 505, 587),
        calendar = region(385, 63, 778, 549),
        today_button = region(511, 552, 654, 584),
    }

    self[1] = layout
end

function DashboardView:holdAwake()
    self.previous_pause = PluginShare.pause_auto_suspend
    self.previous_keepalive = PluginShare.keepalive
    if Device:isKindle() then
        local pipe = io.popen("lipc-get-prop com.lab126.powerd preventScreenSaver 2>/dev/null")
        if pipe then
            local value = pipe:read("*l")
            pipe:close()
            if value == "0" or value == "1" then
                self.previous_screensaver = value
            end
        end
    end

    PluginShare.pause_auto_suspend = true
    PluginShare.keepalive = true

    if self.previous_screensaver == "0" then
        os.execute(
            "lipc-set-prop com.lab126.powerd preventScreenSaver 1"
        )
    end
end

function DashboardView:refreshRegion(name)
    UIManager:setDirty(self, "ui", self[1].refresh_regions[name])
end

function DashboardView:start()
    self.refresh_callback = function()
        if not self.active or self.suspended then return end

        local now = os.time()
        local day = math.floor((now + IST_OFFSET) / 86400)
        local clock_changed = math.floor(now / 60) ~= math.floor(self.clock_time / 60)
        local day_changed = day ~= self.ist_day
        local battery_changed
        if now >= self.next_battery_check then
            local battery = self:getBatteryText()
            local connected = NetworkMgr:isConnected()
            battery_changed = battery ~= self.battery_text or connected ~= self.wifi_connected
            self.battery_text, self.wifi_connected = battery, connected
            self.next_battery_check = now + BATTERY_INTERVAL
        end
        self.clock_time, self.ist_day = now, day
        if day_changed then
            self.weather, self.gold = Weather:display(), Gold:display()
            self:buildLayout()
            UIManager:setDirty(self, "full")
        elseif clock_changed or battery_changed then
            self:buildLayout()
            if clock_changed then self:refreshRegion("clock") end
            if battery_changed then self:refreshRegion("battery") end
        end
        self:scheduleRefresh()
    end

    self.weather_callback = function()
        if not self.active or self.suspended then return end
        UIManager:unschedule(self.weather_callback)
        local weather_changed = Weather:tick()
        local gold_changed = Gold:tick()
        if weather_changed or gold_changed then
            local previous_weather, previous_gold = self.weather, self.gold
            if weather_changed then self.weather = Weather:display() end
            if gold_changed then self.gold = Gold:display() end
            self:buildLayout()
            if weather_changed then
                self:refreshRegion("weather")
                if self.weather.refreshed_at ~= previous_weather.refreshed_at
                        or self.weather.status ~= previous_weather.status then
                    self:refreshRegion("weather_time")
                end
                if self.weather.air_cached ~= previous_weather.air_cached
                        or self.weather.status ~= previous_weather.status then
                    self:refreshRegion("cache_status")
                end
            end
            if gold_changed then
                self:refreshRegion("gold")
                if self.gold.refreshed_at ~= previous_gold.refreshed_at then
                    self:refreshRegion("gold_time")
                end
            end
        end
        if self.active and not self.suspended then
            UIManager:scheduleIn(math.min(Weather:delay(), Gold:delay()), self.weather_callback)
        end
    end

    UIManager:show(self, "ui")
    if not self.active then return end
    self:scheduleRefresh()
    UIManager:scheduleIn(1, self.weather_callback)
    self:holdAwake()
end

function DashboardView:scheduleRefresh()
    UIManager:unschedule(self.refresh_callback)

    UIManager:scheduleIn(
        60 - tonumber(os.date("%S")),
        self.refresh_callback
    )
end

function DashboardView:onSuspend()
    self.suspended = true
    UIManager:unschedule(self.refresh_callback)
    if self.weather_callback then UIManager:unschedule(self.weather_callback) end
end

function DashboardView:onResume()
    if self.active and self.suspended and self.refresh_callback then
        self.suspended = false
        self.refresh_callback()
        if self.weather_callback then self.weather_callback() end
    end
end

function DashboardView:onCloseWidget()
    if not self.active then return end
    self.active = false
    if self.weather_callback then UIManager:unschedule(self.weather_callback) end

    if self.refresh_callback then
        UIManager:unschedule(self.refresh_callback)
    end

    PluginShare.pause_auto_suspend = self.previous_pause
    PluginShare.keepalive = self.previous_keepalive

    if self.previous_screensaver == "0" then
        os.execute("lipc-set-prop com.lab126.powerd preventScreenSaver 0")
    end
    if self.owner and self.owner.dashboard == self then
        self.owner.dashboard = nil
    end
    if Screen:getRotationMode() ~= self.previous_rotation then
        Screen:setRotationMode(self.previous_rotation)
    end

    UIManager:setDirty(nil, "ui")
end

function DashboardView:onIgnoreTap(_, gesture)
    local pos = gesture and gesture.pos
    if pos then
        for _, button in ipairs(self[1].month_buttons) do
            if pos.x >= button.x and pos.x < button.x + button.w
                    and pos.y >= button.y and pos.y < button.y + button.h then
                self.month_offset = button.offset and ((self.month_offset or 0) + button.offset) or 0
                self:buildLayout()
                self:refreshRegion("calendar")
                self:refreshRegion("today_button")
                break
            end
        end
    end
    return true
end

function DashboardView:onHoldClose()
    UIManager:close(self)
    return true
end

local PersonalDashboard = WidgetContainer:extend{
    name = "PersonalDashboard",
    is_doc_only = false,
}

function PersonalDashboard:init()
    Dispatcher:registerAction(
        "personal_dashboard",
        {
            category = "none",
            event = "ShowPersonalDashboard",
            title = _("Personal Dashboard"),
            general = true,
        }
    )

    self.ui.menu:registerToMainMenu(self)
end

function PersonalDashboard:addToMainMenu(menu_items)
    menu_items.personal_dashboard = {
        text = _("Personal Dashboard"),
        sorting_hint = "more_tools",
        callback = function()
            self:onShowPersonalDashboard()
        end,
    }
end

function PersonalDashboard:onShowPersonalDashboard()
    if self.dashboard then return end
    local previous_rotation = Screen:getRotationMode()
    if Screen:getWidth() < Screen:getHeight() then
        Screen:setRotationMode(Screen.DEVICE_ROTATED_CLOCKWISE)
    end
    local ok, dashboard = pcall(DashboardView.new, DashboardView, {
        owner = self,
        previous_rotation = previous_rotation,
    })
    if not ok then
        Screen:setRotationMode(previous_rotation)
        error(dashboard, 0)
    end
    self.dashboard = dashboard
    dashboard:start()
end

return PersonalDashboard
