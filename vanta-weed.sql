-- Weed plants (created automatically on start). Growth is worked out on the server from planted_at and ticks.
-- building: 'spot:<key>' for a grow spot from config.lua, 'house:<name>' for a house (when HousePlants is on).
CREATE TABLE IF NOT EXISTS `vanta_weed_plants` (
  `id` int(11) NOT NULL AUTO_INCREMENT,
  `building` varchar(64) NOT NULL,
  `owner` varchar(50) NOT NULL,
  `sort` varchar(50) NOT NULL,
  `gender` varchar(8) NOT NULL,
  `x` double NOT NULL,
  `y` double NOT NULL,
  `z` double NOT NULL,
  `stage` int(11) NOT NULL DEFAULT 1,
  `progress` int(11) NOT NULL DEFAULT 0,
  `food` int(11) NOT NULL DEFAULT 100,
  `health` int(11) NOT NULL DEFAULT 100,
  `planted_at` int(11) NOT NULL,
  `ticks` int(11) NOT NULL DEFAULT 0,
  PRIMARY KEY (`id`),
  KEY `building` (`building`),
  KEY `owner` (`owner`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
