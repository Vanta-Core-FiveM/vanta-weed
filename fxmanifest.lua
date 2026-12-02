fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'vanta-weed'
author 'Vanta Core (based on qb-weed by Kakarot)'
description 'Grow weed plants for Vanta Core: growth worked out on the server, timed and checked planting, feeding and harvesting'
version '2.0.0'
repository 'https://github.com/Vanta-Core-FiveM/vanta-weed'

-- Resources that use qb-weed's names (qb-houses' client events) keep working.
provide 'qb-weed'

shared_scripts {
    '@vanta-core/shared/locale.lua',
    'locales/en.lua',
    'locales/*.lua',
    'config.lua',
}

-- No progressbar needed: lib/client.lua draws the progress.
client_scripts {
    'lib/client.lua',
    'client/main.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

dependencies {
    'vanta-core',
    'oxmysql',
}
