QBWeed = {}

-- ── Where plants can grow ──────────────────────────────────────────────────
-- Grow spots: places on the map where anyone can plant. The server checks you're inside one.
QBWeed.Spots = {
    grapeseed = { label = 'Grapeseed field', coords = vector3(2224.0, 5577.0, 53.8), radius = 20.0, maxPlants = 40 },
}
QBWeed.MaxPlantsPerPlayer = 10   -- Plants one character can have growing (all spots and houses together)
QBWeed.PlantSpacing = 1.0        -- How close two plants can be

-- Houses: qb-houses (or a housing resource that sends the same client events) tells this resource which house you
-- walked into. The server can't check that house name against a housing resource it doesn't know, so house plants
-- are off by default. When on, house plants belong to whoever planted them and are anchored where they were planted.
QBWeed.HousePlants = false
QBWeed.HouseMaxPlants = 10       -- per house

-- ── Growing (computed on the server from the time that has passed) ─────────
QBWeed.Progress = { -- How much progress a healthy plant gains every GrowthTick
    min = 1,
    max = 3,
}
QBWeed.ShowStages = true -- Show the stages of the plants
QBWeed.GrowthTick = 9.6  -- Minutes between growth updates; nutrition and health change every second one
QBWeed.FoodUsage = 1     -- Nutrition used every second tick
QBWeed.MaxCatchUpTicks = 5000 -- Most ticks worked out at once for a plant (after a long restart)

-- ── Actions (timed on the server) ──────────────────────────────────────────
QBWeed.Distance = 1.5          -- How close to a plant you must be (checked on the server)
QBWeed.PlantTime = 8000        -- ms
QBWeed.HarvestTime = 8000      -- ms
QBWeed.FeedTime = { min = 4000, max = 8000 }
QBWeed.FeedAmount = { min = 40, max = 60 }
QBWeed.BagsNeeded = { min = 12, max = 16 }     -- empty_weed_bag used, and 2g bags of weed made, per harvest
QBWeed.Seeds = { male = { min = 1, max = 2 }, female = { min = 1, max = 6 } } -- seeds back from a harvest
QBWeed.PoliceCanDestroy = true -- Police on duty can destroy any plant

QBWeed.StageLabels = {
    [1] = 'Germination',
    [2] = 'Seedling',
    [3] = 'Vegetative',
    [4] = 'Budding',
    [5] = 'Pre-flowering',
    [6] = 'Flowering',
    [7] = 'Ready for harvest',
}

QBWeed.DefaultProps = {
    [1] = 'bkr_prop_weed_01_small_01c',
    [2] = 'bkr_prop_weed_01_small_01b',
    [3] = 'bkr_prop_weed_01_small_01a',
    [4] = 'bkr_prop_weed_med_01b',
    [5] = 'bkr_prop_weed_lrg_01a',
    [6] = 'bkr_prop_weed_lrg_01b',
    [7] = 'bkr_prop_weed_lrg_01b',
}

-- seed item: weed_<name>_seed, harvest item: `item`
QBWeed.Plants = {
    ogkush = { label = 'OGKush 2g', item = 'weed_ogkush', stages = QBWeed.DefaultProps, highestStage = 7 },
    amnesia = { label = 'Amnesia 2g', item = 'weed_amnesia', stages = QBWeed.DefaultProps, highestStage = 7 },
    skunk = { label = 'Skunk 2g', item = 'weed_skunk', stages = QBWeed.DefaultProps, highestStage = 7 },
    ak47 = { label = 'AK47 2g', item = 'weed_ak47', stages = QBWeed.DefaultProps, highestStage = 7 },
    purplehaze = { label = 'Purple Haze 2g', item = 'weed_purplehaze', stages = QBWeed.DefaultProps, highestStage = 7 },
    whitewidow = { label = 'White Widow 2g', item = 'weed_whitewidow', stages = QBWeed.DefaultProps, highestStage = 7 },
}

Config = Config or {}
-- vanta-target on the plants; the [E] prompt is used when it's off (UseTarget false) or missing
Config.UseTarget = GetConvar('UseTarget', 'true') ~= 'false' and GetResourceState('vanta-target') ~= 'missing'
