fx_version 'cerulean'
game 'gta5'

name 'pvp-killfeed-stats'
author 'openlewa'
description 'Killfeed, combat stats, and leaderboard API'
version '1.0.0'

lua54 'yes'
use_experimental_fxv2_oal 'yes'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua'
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server.lua'
}

client_script 'client.lua'
