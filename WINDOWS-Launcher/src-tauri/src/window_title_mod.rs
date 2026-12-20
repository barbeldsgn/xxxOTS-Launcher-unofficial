use crate::updater::atomic_write_file_windows;
use std::fs;
use std::path::Path;

pub const WINDOW_TITLE_MOD_REL_DIR: &str = "mods/xxx_window_title";

const OTMOD_CONTENT: &str = r#"// [AI-CREATED] UI: xxx_window_title | Ref: OTClient 4.x mod manifest
Module
  name: xxx_window_title
  description: Dynamic character name, level and vocation window title managed by XXXOTS Windows Launcher
  author: XXXOTS Windows Launcher
  sandboxed: true
  autoload: true
  autoload-priority: 1000
  scripts: [ xxx_window_title ]
  @onLoad: init()
  @onUnload: terminate()
"#;

const LUA_SCRIPT_CONTENT: &str = r#"-- [AI-CREATED] Feature: xxx_window_title | Ref: OTClient 4.x g_window/g_game API
local config = {
  enabled = true,
  serverName = 'XXXOTS Long',
}

local refreshEvents = {}
local isHooked = false

local CANARY_VOCATION_SHORT = {
  [1] = 'K',
  [2] = 'P',
  [3] = 'S',
  [4] = 'D',
  [5] = 'M',
  [11] = 'EK',
  [12] = 'RP',
  [13] = 'MS',
  [14] = 'ED',
  [15] = 'EM',
}

local NAME_VOCATION_SHORT = {
  ['elite knight'] = 'EK',
  ['royal paladin'] = 'RP',
  ['master sorcerer'] = 'MS',
  ['elder druid'] = 'ED',
  ['exalted monk'] = 'EM',
  ['knight'] = 'K',
  ['paladin'] = 'P',
  ['sorcerer'] = 'S',
  ['druid'] = 'D',
  ['monk'] = 'M',
}

local function clearRefreshEvents()
  for i = 1, #refreshEvents do
    removeEvent(refreshEvents[i])
  end
  refreshEvents = {}
end

local function loadConfig()
  local ok, loaded = pcall(dofile, 'title_config.lua')
  if ok and type(loaded) == 'table' then
    if type(loaded.enabled) == 'boolean' then
      config.enabled = loaded.enabled
    end
    if type(loaded.serverName) == 'string' and loaded.serverName ~= '' then
      config.serverName = loaded.serverName
    end
  end
end

local function safeSetTitle(title)
  if not g_window or type(g_window.setTitle) ~= 'function' then
    return
  end
  pcall(g_window.setTitle, title)
end

local function resolveVocationShort(player)
  if not player then
    return ''
  end

  if type(player.getVocationName) == 'function' then
    local okName, vocName = pcall(player.getVocationName, player)
    if okName and type(vocName) == 'string' and vocName ~= '' then
      local mapped = NAME_VOCATION_SHORT[string.lower(vocName)]
      if mapped then
        return mapped
      end
    end
  end

  local rawVoc = nil
  if type(player.getVocation) == 'function' then
    local okVoc, val = pcall(player.getVocation, player)
    if okVoc then
      rawVoc = val
    end
  end

  if type(rawVoc) == 'string' then
    local mapped = NAME_VOCATION_SHORT[string.lower(rawVoc)]
    if mapped then
      return mapped
    end
  end

  local vocId = tonumber(rawVoc) or 0

  -- Prefer native OTClient gamelib vocation helpers when present (handles both Canary and TFS IDs)
  if type(player.isKnight) == 'function' then
    local okK, isK = pcall(player.isKnight, player)
    if okK and isK then
      return (vocId == 11 or vocId == 8) and 'EK' or 'K'
    end
  end
  if type(player.isPaladin) == 'function' then
    local okP, isP = pcall(player.isPaladin, player)
    if okP and isP then
      return (vocId == 12 or vocId == 7) and 'RP' or 'P'
    end
  end
  if type(player.isSorcerer) == 'function' then
    local okS, isS = pcall(player.isSorcerer, player)
    if okS and isS then
      return (vocId == 13 or vocId == 5) and 'MS' or 'S'
    end
  end
  if type(player.isDruid) == 'function' then
    local okD, isD = pcall(player.isDruid, player)
    if okD and isD then
      return (vocId == 14 or vocId == 6) and 'ED' or 'D'
    end
  end
  if type(player.isMonk) == 'function' then
    local okM, isM = pcall(player.isMonk, player)
    if okM and isM then
      return (vocId == 15 or vocId == 10) and 'EM' or 'M'
    end
  end

  return CANARY_VOCATION_SHORT[vocId] or ''
end

local function updateWindowTitle()
  if not config.enabled then
    return
  end

  if not g_game or not g_game.isOnline() then
    safeSetTitle(config.serverName)
    return
  end

  local player = g_game.getLocalPlayer()
  local charName = ''
  if player and type(player.getName) == 'function' then
    local okN, n = pcall(player.getName, player)
    if okN and type(n) == 'string' then
      charName = n
    end
  end
  if charName == '' and type(g_game.getCharacterName) == 'function' then
    local okC, n = pcall(g_game.getCharacterName)
    if okC and type(n) == 'string' then
      charName = n
    end
  end

  if charName == '' then
    safeSetTitle(config.serverName)
    return
  end

  local level = 0
  if player and type(player.getLevel) == 'function' then
    local okL, lvl = pcall(player.getLevel, player)
    if okL and tonumber(lvl) then
      level = tonumber(lvl)
    end
  end

  local vocShort = resolveVocationShort(player)
  local sep = ' \226\128\162 ' -- UTF-8 bullet " • " matching macOS title bar

  if level > 0 then
    safeSetTitle(charName .. sep .. tostring(level) .. vocShort .. sep .. config.serverName)
  elseif vocShort ~= '' then
    safeSetTitle(charName .. sep .. vocShort .. sep .. config.serverName)
  else
    safeSetTitle(charName .. sep .. config.serverName)
  end
end

local function onGameStart()
  clearRefreshEvents()
  updateWindowTitle()
  -- Re-check shortly after login because BasicData (vocation) can arrive right after GameStart
  refreshEvents[#refreshEvents + 1] = scheduleEvent(updateWindowTitle, 250)
  refreshEvents[#refreshEvents + 1] = scheduleEvent(updateWindowTitle, 1200)
end

local function onGameEnd()
  clearRefreshEvents()
  if config.enabled then
    safeSetTitle(config.serverName)
  end
end

local function onPlayerDataChanged()
  updateWindowTitle()
end

function init()
  loadConfig()
  if not config.enabled then
    return
  end

  isHooked = true
  connect(g_game, {
    onGameStart = onGameStart,
    onGameEnd = onGameEnd,
  })
  connect(LocalPlayer, {
    onLevelChange = onPlayerDataChanged,
    onVocationChange = onPlayerDataChanged,
  })

  if g_game and g_game.isOnline() then
    onGameStart()
  else
    safeSetTitle(config.serverName)
  end
end

function terminate()
  clearRefreshEvents()
  if isHooked then
    disconnect(g_game, {
      onGameStart = onGameStart,
      onGameEnd = onGameEnd,
    })
    disconnect(LocalPlayer, {
      onLevelChange = onPlayerDataChanged,
      onVocationChange = onPlayerDataChanged,
    })
    isHooked = false
  end
end
"#;

fn build_config_lua(enabled: bool, server_display_name: &str) -> String {
    let escaped_name = server_display_name.replace('\\', "\\\\").replace('\'', "\\'");
    format!(
        "-- [AI-CREATED] Feature: xxx_window_title_config | Ref: XXXOTS Windows Launcher\n\
         -- Managed automatically by XXXOTS Launcher for Windows (do not edit manually).\n\
         return {{\n\
           enabled = {},\n\
           serverName = '{}',\n\
         }}\n",
        if enabled { "true" } else { "false" },
        escaped_name
    )
}

/// Synchronizes the launcher-managed `mods/xxx_window_title` OTClient Lua mod inside an installed
/// client folder. Never touches or patches the `.exe` binary.
pub fn sync_window_title_mod(
    client_dir: &Path,
    server_display_name: &str,
    enabled: bool,
) -> Result<bool, String> {
    if !client_dir.is_dir() || !client_dir.join("init.lua").is_file() {
        return Ok(false);
    }

    let mod_dir = client_dir.join("mods").join("xxx_window_title");
    fs::create_dir_all(&mod_dir)
        .map_err(|e| format!("Nie można utworzyć folderu moda tytułu okna: {}", e))?;

    let config_lua = build_config_lua(enabled, server_display_name);

    atomic_write_file_windows(&mod_dir.join("xxx_window_title.otmod"), OTMOD_CONTENT.as_bytes())?;
    atomic_write_file_windows(&mod_dir.join("xxx_window_title.lua"), LUA_SCRIPT_CONTENT.as_bytes())?;
    atomic_write_file_windows(&mod_dir.join("title_config.lua"), config_lua.as_bytes())?;

    Ok(true)
}
