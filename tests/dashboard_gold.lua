-- Run with the same rapidjson module used by KOReader.
local json = require("rapidjson")
local gold = dofile(arg[1] or "personaldashboard.koplugin/gold.lua")
local cache = "/mnt/us/koreader/settings/gold_rates.json"
local actual_open, actual_remove, actual_rename = io.open, os.remove, os.rename
local actual_time, actual_execute, actual_tmpname = os.time, os.execute, os.tmpname
local now = 1795888800 -- 28 November 2026 18:00 UTC, 23:30 IST.
local files, requests, writes = {}, {}, 0
os.time = function() return now end
os.tmpname = function() return "/tmp/dashboard-gold-fixture" end
os.remove = function(path) files[path] = nil end
os.rename = function(from, to)
    files[to], files[from] = files[from], nil
    return true
end
os.execute = function(command)
    assert(command:find("--proto '=https'", 1, true))
    assert(command:find("x-oigt-header: GITPL", 1, true))
    assert(command:find("x-requested-with: XMLHttpRequest", 1, true))
    assert(command:find("accept: */*", 1, true))
    assert(command:find("referer: https://www.goodreturns.in/gold-rates/bangalore.html", 1, true))
    assert(command:find("Chrome/133.0.0.0", 1, true))
    assert(command:sub(-1) == "&")
    requests[#requests + 1] = assert(command:match("date=(%d%d%d%d%-%d%d%-%d%d)"))
end
io.open = function(path, mode)
    if mode == "wb" then
        assert(path == cache .. ".tmp")
        return { write = function(_, data) files[path] = data; writes = writes + 1; return true end,
            close = function() return true end }
    end
    if files[path] then
        return { read = function() return files[path] end, close = function() end }
    end
end

local function response(day, gold22, gold24)
    return json.encode({
        current_date = day .. " November 2026",
        currency_symbol = "₹",
        gold_price_22K = gold22,
        gold_price_24K = gold24,
    })
end

local function complete(body)
    files[gold.pending.path .. ".done"] = body
    assert(gold:tick())
end

assert(not gold:tick() and requests[1] == "2026-11-28" and gold:delay() == 2)
complete(response("28", "₹11,700", "₹12,800"))
assert(not gold:tick() and requests[2] == "2026-11-27")
complete(response("27", "₹11,700", "₹12,800"))
assert(gold:display().change22 == "No change")
assert(gold:delay() == 41400)
now = now + 1800
assert(not gold:tick() and #requests == 2 and gold:delay() == 39600)
assert(gold:display().status == "Rates for 2026-11-28")
now = now + 39600
assert(not gold:tick() and requests[3] == "2026-11-29" and gold:delay() == 2)
complete(response("29", "₹11,720", "₹12,786"))
assert(not gold:tick() and #requests == 3 and gold:delay() == 43200)
local display = gold:display()
assert(display.gold22 == "₹11,720" and display.gold24 == "₹12,786")
assert(display.refreshed_at == now and display.status == nil)
assert(display.change22 == "▲ 20 (0.17%)" and display.change24 == "▼ 14 (0.11%)")
assert(writes == 3 and json.decode(files[cache]).records["2026-11-29"])
local restored = dofile(arg[1] or "personaldashboard.koplugin/gold.lua")
restored:load()
assert(restored:display().gold22 == display.gold22 and restored:delay() == 43200)

local bad_responses = {
    response("28", "₹11,720", "₹12,786"),
    response("29", "₹11,7,20", "₹12,786"),
    response("29", "₹0", "₹12,786"),
    response("29", nil, "₹12,786"),
    response("29", "₹11,720", "₹12,786") .. " trailing text",
    "{invalid JSON",
}
now = now + 43200
for _, bad in ipairs(bad_responses) do
    assert(not gold:tick() and gold.pending)
    complete(bad)
    assert(gold:display().status:find("Stale", 1, true))
    assert(gold:display().gold22 == "₹11,720" and writes == 3)
    assert(not gold:tick() and gold:delay() == 43200)
    gold.attempts["2026-11-29"] = nil
end
assert(not gold:tick() and gold.pending)
files[gold.pending.path .. ".fail"] = "failed"
assert(gold:tick() and gold:display().gold24 == "₹12,786" and not gold:tick())

io.open, os.remove, os.rename = actual_open, actual_remove, actual_rename
os.time, os.execute, os.tmpname = actual_time, actual_execute, actual_tmpname
print("Dashboard gold checks passed")
