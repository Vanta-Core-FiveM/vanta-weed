# vanta-weed

Grow weed for [Vanta Core](https://github.com/Vanta-Core-FiveM/vanta-core). Forked from qb-weed.

- **Planting:** use a seed (`weed_skunk_seed`, `weed_ogkush_seed`, ...) inside a grow spot (`QBWeed.Spots` in
  `config.lua`; one example at the Grapeseed field) to plant it in front of you.
- **Growing:** seven stages, from germination to ready for harvest. Plants use nutrition over time; under 50% they
  lose health, and at 0 health they die. Growth carries on while you're away and while the server is off.
- **Feeding:** use `weed_nutrition` next to one of your plants.
- **Harvesting:** at a ripe plant you own, use the vanta-target option on the plant (or press `E` with
  `setr UseTarget false` or without vanta-target). You need 12-16 `empty_weed_bag`s; you get as many 2g bags of
  that strain and 1-2 seeds back (1-6 from a female plant). Dead plants can be removed the same way.
- **Police** on duty can destroy any plant (target option or `E`).
- **Houses:** with `QBWeed.HousePlants = true`, players can also grow inside houses from qb-houses (or a housing
  resource that sends the same client events). Off by default; see below.

## Requirements

- [vanta-core](https://github.com/Vanta-Core-FiveM/vanta-core) and [oxmysql](https://github.com/overextended/oxmysql)
- [vanta-inventory](https://github.com/Vanta-Core-FiveM/vanta-inventory)
- The items above in `vanta-core/shared/items.lua` (they're in the default list)

## Installation

Put this folder in your `resources` directory and add, after `vanta-core` and `vanta-inventory`:

```cfg
ensure vanta-weed
```

The `vanta_weed_plants` table is created on start (`vanta-weed.sql`). It also answers to the `qb-weed` name.
Settings are in `config.lua`. Plants from qb-weed's `house_plants` table are not carried over (they belonged to
houses this resource can't check).

### For other resources

A housing resource can let players grow at home by sending, on the client, `qb-weed:client:getHousePlants` (with the
house name) when a player walks in and `qb-weed:client:leaveHouse` when they leave, like qb-houses does, and turning
on `QBWeed.HousePlants`. The server can't check that house name itself, so house plants belong to the player who
planted them, stay where they were planted, and count towards that player's limit.

## Security

Clients only ask. The server:

- decides where you are: inside a grow spot (its own position check), or in a house when turned on;
- places the plant 0.75 m in front of you from your server-side position and heading, keeps plants apart, and
  limits plants per spot, per house and per player;
- picks the gender, the growth, the nutrition from feeding, the bags and seeds from a harvest;
- times planting, feeding and harvesting (a finish that comes too early does nothing) and checks the seed, the
  plant food and the bags in your inventory before taking them;
- only lets you feed, harvest or remove your own plants, standing next to them (police can destroy any);
- uses parameterised SQL everywhere.

### Changes from qb-weed

- **Free weed and seeds from anywhere:** `qb-weed:server:harvestPlant` gave seeds for an amount the client sent, for
  any plant id and house name, without checking the plant was ripe, who owned it or where the player was.
- **Plants anywhere, for free:** `qb-weed:server:placePlant` inserted a plant at any coordinates, strain and house
  the client named, and the seed was removed by a separate event (`removeSeed`) the client could just not send.
- **Any plant could be deleted** by anyone with `qb-weed:server:removeDeathPlant` (it didn't check it was dead).
- **Feeding** took the nutrition amount from the client (`qb-weed:server:foodPlant`, any amount, any plant) and
  removed the item without checking it was there.
- Growth ran as a loop rewriting every plant in the database every tick, and stopped while the server was off;
  now it's worked out from the time, in memory, and changed plants are saved.
- Fixed: the planting animation table unlocked the inventory straight away (`inv_busy` set inside the anim table),
  `stages['stage-a']` (plants use numbered stages), and harvesting crashed when the player wasn't loaded.
- Replaced: the `progressbar` progress bar with lib/client.lua's.
- No longer needs qb-houses: grow spots work on their own.

## Testing

```sh
lua tools/test_server.lua
```

Runs the server code against fake natives (82 checks: the old events are gone, growth from time (stages,
nutrition, health, catching up after downtime), planting (spot, seed, timing, position, spacing, limits), feeding
(item, owner, server amount), harvesting (ripe, distance, owner, bags, seeds, once), dead plants, police, houses on
and off, the plant list, saving, client files compiling and every text key).

## Credits

Based on qb-weed by Kakarot and the QBCore Framework team; their history is kept in this repository's git log.

## License

GPL-3.0, like qb-weed (see LICENSE).
