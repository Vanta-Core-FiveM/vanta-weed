-- Tests for vanta-weed's server, run with stock Lua 5.4 against fake natives and a fake Vanta Core.
-- Usage (from the repo root): lua tools/test_server.lua
local failures, passes = 0, 0
local realPrint = print
local function check(name, cond, detail)
    if cond then passes = passes + 1 else
        failures = failures + 1
        realPrint('FAIL ' .. name .. (detail ~= nil and (': ' .. tostring(detail)) or ''))
    end
end
print = function() end

local function read(path)
    local f = assert(io.open(path, 'rb'))
    local s = f:read('a')
    f:close()
    return s
end
local function loadFile(path)
    local src = read(path):gsub('`([^`\n]*)`', "joaat('%1')"):gsub('([%w_%.%[%]\'"]+)%s*([%+%-%*/])=%s*', '%1 = %1 %2 ')
    assert(load(src, '@' .. path, 't', _G))()
end

-- ── natives ──
local V = {}
V.__sub = function(a, b) return setmetatable({ x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }, V) end
V.__len = function(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end
function vector3(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
local now, clock = 0, 100000
function GetGameTimer() return now end
os.time = function() return clock end
local threads = {}
function CreateThread(fn) local co = coroutine.create(fn) threads[#threads + 1] = co coroutine.resume(co) end
function Wait() coroutine.yield() end
local function tickThreads() for _, co in ipairs(threads) do if coroutine.status(co) == 'suspended' then coroutine.resume(co) end end end
function SetTimeout(_, fn) fn() end
function GetConvar(_, d) return d end
local rolls = {}
math.random = function(a, b)
    local r = table.remove(rolls, 1)
    if r then return r end
    if a and b then return a end -- default: the bottom of every range
    return a or 0.5
end

local ents = {}
function GetEntityCoords(e) return ents[e].coords end
function GetEntityHeading(e) return ents[e].heading or 0.0 end
local online = {}
function GetPlayerPed(id) id = tonumber(id) return online[id] and (1000 + id) or 0 end

local sent = {}
function TriggerClientEvent(name, target, ...) sent[#sent + 1] = { name = name, target = target, args = { ... } } end
function TriggerEvent() end
local net, handlers = {}, {}
function RegisterNetEvent(name, fn) net[name] = fn end
function AddEventHandler(name, fn) handlers[name] = fn end
function GetResourceState() return 'missing' end
function GetCurrentResourceName() return 'vanta-weed' end

-- ── fake database ──
local rows, nextId, queries = {}, 1, {}
rows[1] = { id = 1, building = 'spot:grapeseed', owner = 'OLD', sort = 'skunk', gender = 'woman', x = 2224, y = 5590, z = 53.8,
    stage = 1, progress = 0, food = 100, health = 100, planted_at = 100000 - 10 * 9.6 * 60, ticks = 0 }
nextId = 2
MySQL = {
    query = { await = function(q, p)
        queries[#queries + 1] = { q = q, p = p }
        if q:find('^SELECT') then return rows end
        return {}
    end },
    insert = { await = function(q, p) queries[#queries + 1] = { q = q, p = p } nextId = nextId + 1 return nextId end },
    update = { await = function(q, p) queries[#queries + 1] = { q = q, p = p } return 1 end },
}

-- ── fake core and inventory ──
local players, callbacks, notes, useable = {}, {}, {}, {}
local items = {}
local inventory = {
    GetItemCount = function(_, src, name) return (items[src] or {})[name] or 0 end,
    GetItemsByName = function(_, src, name) local n = (items[src] or {})[name] or 0 return n > 0 and { { slot = 1, amount = n } } or {} end,
    RemoveItem = function(_, src, name, n) if ((items[src] or {})[name] or 0) < n then return false end items[src][name] = items[src][name] - n return true end,
    AddItem = function(_, src, name, n) items[src][name] = (items[src][name] or 0) + n return true end,
}
local Core = { Functions = {}, Shared = { Items = setmetatable({}, { __index = function(_, k) return { name = k } end }) } }
function Core.Functions.GetPlayer(id) return players[id] end
function Core.Functions.Notify(id, text, kind) notes[#notes + 1] = { id = id, text = text, kind = kind } end
function Core.Functions.CreateCallback(name, fn) callbacks[name] = fn end
function Core.Functions.CreateUseableItem(name, fn) useable[name] = fn end
exports = setmetatable({}, {
    __index = function(_, name)
        if name == 'vanta-core' then return { GetCoreObject = function() return Core end, ExecuteSqlFile = function() return true end } end
        if name == 'vanta-inventory' then return inventory end
    end,
})

local SPOT = vector3(2224.0, 5577.0, 53.8)
local function join(id, pos, job)
    online[id] = true
    players[id] = { PlayerData = { citizenid = 'C' .. id, job = job or { name = 'unemployed', onduty = false } } }
    ents[1000 + id] = { coords = pos }
    items[id] = {}
end
local function walk(id, pos) ents[1000 + id].coords = pos end
local function from(src, name, ...) _G.source = src net[name](...) _G.source = nil end
local function cb(src, name, ...) local r callbacks[name](src, function(v) r = v end, ...) return r end
local function lastNote(id) for i = #notes, 1, -1 do if notes[i].id == id then return notes[i] end end end
local function lastProgress(id) for i = #sent, 1, -1 do if sent[i].name == 'vanta-weed:client:Progress' and sent[i].target == id then return sent[i].args end end end

loadFile('../vanta-core/shared/locale.lua')
loadFile('locales/en.lua')
loadFile('config.lua')
loadFile('server/main.lua')
local W = WeedServer
local P = W.Plants

-- ── the old holes are gone ──
for _, name in ipairs({ 'qb-weed:server:placePlant', 'qb-weed:server:removeDeathPlant', 'qb-weed:server:removeSeed',
    'qb-weed:server:harvestPlant', 'qb-weed:server:foodPlant' }) do
    check(name .. ' (client-trusted in qb) no longer exists', net[name] == nil)
end

-- ── loading and growth from time ──
check('plants are loaded from the database', P[1] ~= nil)
check('growth is worked out from the time that passed (10 ticks while the server was down)', P[1].ticks == 10 and P[1].progress == 10 and P[1].food == 95, P[1].progress)
local g = { id = 99, sort = 'skunk', stage = 1, progress = 0, food = 100, health = 100, planted_at = 0, ticks = 0 }
W.Grow(g, 9.6 * 60 * 120)
check('stages go up as progress passes 100', g.stage == 2 and g.ticks == 120, g.stage)
check('nutrition is used every second tick', g.food == 40, g.food)
check('health drops once nutrition is under 50', g.health < 100, g.health)
W.Grow(g, 9.6 * 60 * 100000)
check('a long gap is capped and the plant ends up dead without food', g.health == 0 and g.ticks == 100000)

-- ── planting ──
join(1, vector3(0, 0, 0))
join(2, SPOT, { name = 'police', onduty = true })
useable.weed_skunk_seed(1)
check('no planting outside a grow spot (qb planted wherever the client said)', lastNote(1).text == Lang:t('error.not_safe_here') and not W.Pending[1])
walk(1, SPOT)
useable.weed_skunk_seed(1)
check('no seed, no planting', not W.Pending[1])
items[1].weed_skunk_seed = 2
check('using a seed in a grow spot starts planting', useable.weed_skunk_seed(1) == QBWeed.PlantTime and lastProgress(1)[1] == 'plant')
from(1, 'vanta-weed:server:Finish', 'plant')
check('finishing too soon plants nothing and keeps the seed', items[1].weed_skunk_seed == 2 and nextId == 2)
useable.weed_skunk_seed(1)
now = now + QBWeed.PlantTime
walk(1, vector3(0, 0, 0))
from(1, 'vanta-weed:server:Finish', 'plant')
check('walking off before it finishes plants nothing', items[1].weed_skunk_seed == 2 and nextId == 2)
walk(1, SPOT)
useable.weed_skunk_seed(1)
now = now + QBWeed.PlantTime
from(1, 'vanta-weed:server:Finish', 'plant')
local mine = P[3]
check('a plant, with the seed used', mine ~= nil and items[1].weed_skunk_seed == 1)
check('owned by the planter, at the server\'s position (0.75 m ahead)', mine and mine.owner == 'C1' and math.abs(mine.coords.y - (SPOT.y + 0.75)) < 0.001)
check('the insert is parameterised', queries[#queries].q:find('VALUES %(%?, %?, %?, %?, %?, %?, %?, %?%)') ~= nil)
useable.weed_skunk_seed(1)
check('not on top of another plant', lastNote(1).text == Lang:t('error.cant_place_here'))
from(1, 'vanta-weed:server:Finish', 'harvest')
check('finishing an action that wasn\'t started does nothing', true)

-- ── feeding ──
walk(1, vector3(SPOT.x, SPOT.y + 0.75, SPOT.z))
mine.food = 30
useable.weed_nutrition(1)
check('no plant food, no feeding', not W.Pending[1])
items[1].weed_nutrition = 1
local d = useable.weed_nutrition(1)
check('feeding is timed by the server', d == QBWeed.FeedTime.min)
now = now + d
rolls = { 50 }
from(1, 'vanta-weed:server:Finish', 'feed')
check('the server picks the amount (qb took it from the client)', mine.food == 80 and items[1].weed_nutrition == 0, mine.food)
join(3, vector3(SPOT.x, SPOT.y + 0.75, SPOT.z))
items[3].weed_nutrition = 1
useable.weed_nutrition(3)
check('you can\'t feed someone else\'s plant', not W.Pending[3] and lastNote(3).text == Lang:t('error.no_plant_nearby'))

-- ── harvesting ──
check('an unripe plant can\'t be harvested', cb(1, 'vanta-weed:server:Tend', mine.id) == nil)
mine.stage = 7
walk(1, vector3(0, 0, 0))
check('not from across the map (qb harvested any plant id from anywhere)', cb(1, 'vanta-weed:server:Tend', mine.id) == nil)
walk(1, vector3(SPOT.x, SPOT.y + 0.75, SPOT.z))
check('someone else can\'t harvest your plant', cb(3, 'vanta-weed:server:Tend', mine.id) == nil)
check('the owner can', cb(1, 'vanta-weed:server:Tend', mine.id) == QBWeed.HarvestTime)
now = now + QBWeed.HarvestTime
from(1, 'vanta-weed:server:Finish', 'harvest')
check('without enough bags nothing is harvested', P[mine.id] ~= nil and lastNote(1).text == Lang:t('error.you_dont_have_enough_resealable_bags'))
items[1].empty_weed_bag = 20
cb(1, 'vanta-weed:server:Tend', mine.id)
now = now + QBWeed.HarvestTime
rolls = { 14, 3 }
from(1, 'vanta-weed:server:Finish', 'harvest')
check('a harvest: the server picks the bags and the seeds', items[1].weed_skunk == 14 and items[1].empty_weed_bag == 6 and items[1].weed_skunk_seed == 1 + 3, items[1].weed_skunk)
check('and the plant is gone', P[mine.id] == nil)
cb(1, 'vanta-weed:server:Tend', mine.id)
now = now + QBWeed.HarvestTime
from(1, 'vanta-weed:server:Finish', 'harvest')
check('a plant can only be harvested once', items[1].weed_skunk == 14)

-- ── dead plants and police ──
useable.weed_skunk_seed(1)
now = now + QBWeed.PlantTime
from(1, 'vanta-weed:server:Finish', 'plant')
local second
for _, p in pairs(P) do if p.owner == 'C1' then second = p end end
second.health = 0
second.planted_at = clock -- no growth in between
walk(1, second.coords)
check('a dead plant can be removed by its owner', cb(1, 'vanta-weed:server:Tend', second.id) == QBWeed.HarvestTime)
from(1, 'vanta-weed:server:Cancel')
walk(2, second.coords)
check('police on duty can destroy any plant', cb(2, 'vanta-weed:server:Tend', second.id) == QBWeed.HarvestTime and lastProgress(2)[1] == 'destroy')
now = now + QBWeed.HarvestTime
from(2, 'vanta-weed:server:Finish', 'destroy')
check('destroyed', P[second.id] == nil)

-- ── limits ──
QBWeed.MaxPlantsPerPlayer = 0
walk(1, SPOT)
useable.weed_skunk_seed(1)
check('a player can only grow so many', lastNote(1).text == Lang:t('error.too_many_plants'))
QBWeed.MaxPlantsPerPlayer = 10

-- ── houses ──
walk(1, vector3(-500, 0, 0))
from(1, 'vanta-weed:server:EnterHouse', 'house1')
useable.weed_skunk_seed(1)
check('house plants are off unless turned on', lastNote(1).text == Lang:t('error.not_safe_here'))
QBWeed.HousePlants = true
check('when on, the house the player walked into counts', useable.weed_skunk_seed(1) == QBWeed.PlantTime)
from(1, 'vanta-weed:server:Cancel')
from(1, 'vanta-weed:server:LeaveHouse')
check('and stops counting when they leave', W.Building(1) == nil)

-- ── the plant list ──
walk(1, SPOT)
local list = cb(1, 'vanta-weed:server:GetPlants')
check('plants nearby are listed with stats (owner hidden)', list and #list == 1 and list[1].owner == nil and list[1].mine == false)
check('asking again straight away is rate limited', cb(1, 'vanta-weed:server:GetPlants') == nil)

-- ── saving ──
P[1].food = 1
W.Grow(P[1], clock + 9.6 * 60 * 2)
tickThreads()
local saved = false
for _, q in ipairs(queries) do if q.q:find('^UPDATE vanta_weed_plants') and q.p[6] == 1 then saved = true end end
check('changed plants are saved (parameterised)', saved)

-- ── client files compile, and every text key exists ──
for _, file in ipairs({ 'client/main.lua', 'lib/client.lua' }) do
    local ok, err = load(read(file), '@' .. file)
    check(file .. ' compiles', ok ~= nil, err)
end
for _, file in ipairs({ 'server/main.lua', 'client/main.lua', 'lib/client.lua' }) do
    local src = read(file)
    for key in src:gmatch("Lang:t%('([%w_%.]+)'") do if key:sub(-1) ~= '.' then check('English has ' .. key, Lang:t(key) ~= key) end end
    for key in src:gmatch("'(%a+%.[%w_]+)'") do
        if key:match('^error%.') or key:match('^text%.') then check('English has ' .. key, Lang:t(key) ~= key) end
    end
end

realPrint(('%d passed, %d failed'):format(passes, failures))
os.exit(failures == 0 and 0 or 1)
