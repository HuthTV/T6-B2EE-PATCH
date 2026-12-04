/* Const macros */
#define B2EE_VER "1.0-dev" //"1.0" only in the release commit
#define CFG_FILE "B2EE/B2EE.cfg"
#define SPEED_CFG_PREFIX "hud_speed_"
#define COLOR_CFG_PREFIX "color_"
#define DIGITS "0123456789"
#define HEX_DIGITS "0123456789abcdef"
#define SUPER_TIME_FILE "B2EE/B2EE_super.dat"
#define STATS_FILE "B2EE/B2EE.stats"
#define GIT_LINK "github.com/B2ORG/T6-B2EE-PATCH"
#define COL_BLACK "^0"
#define COL_RED "^1"
#define COL_GREEN "^2"
#define COL_YELLOW "^3"
#define COL_BLUE "^4"
#define COL_LIGHT_BLUE "^5"
#define COL_PURPLE "^6"
#define COL_WHITE "^7"
#define COL_VARIABLE "^8"
#define COL_GREY "^9"
#define SUPER_Y_INCREMENT 305
#define SUPER_EMP_LIGHTS 2 //lamp posts the Richtofen EMP step needs in Super mode with 2emp on (vanilla 4)
#define VANILLA_EMP_LIGHTS 4
#define TIMER_Y_INCREMENT 16
#define TIMER_X_OFFSET 2
#define HUD_SORT 2000 //B2EE HUD draws over the game's own HUD (end screen background is sort 100)
#define TIMER_FONT_SCALE 1.4
#define TIMER_LABEL_GAP 3
#define GLYPH_CHARS " ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789/-."
#define GLYPH_DX "8,18,19,19,19,16,15,19,19,8,17,17,15,22,19,19,18,21,19,18,17,19,18,25,18,18,16,17,17,17,17,17,12,17,17,8,8,15,8,25,17,17,17,17,15,16,11,17,16,22,16,16,14,19,9,17,19,19,18,19,17,19,18,18,12,7"
#define IS_SOLO (level.players.size == 1)

/* Function macros */
#define FS_WRITE_CLOSE(path, data) owc_handle = fs_fopen(path, "write"); fs_write(owc_handle, data); fs_fclose(owc_handle)
#define FS_READ_CLOSE(path, data) orc_handle = fs_fopen(path, "read"); data = fs_read(orc_handle); fs_fclose(orc_handle)

#include maps\mp\_utility;
#include maps\mp\zombies\_zm;
#include maps\mp\zombies\_zm_utility;
#include maps\mp\gametypes_zm\_hud_util;
#include common_scripts\utility;

//B2 core (b2core submodule): compile.py stages these headers and appends the core's functions
#inline core\b2;
#inline core\b2core;

/*
 ************************************************************************************************************
 ********************************************** INITIALIZATION **********************************************
 ************************************************************************************************************
 Entry point: config, flags and dvars at load, player hooks, then the split loop
*/

init()
{
    if(level.scr_zm_ui_gametype_group != "zclassic") return; //dont run on survival maps
    if(isdefined(level.practice_version)) return; //set by every practice tool

    init_b2ee_config();
    init_b2ee_flags();
    init_b2ee_dvars();

    if(getDvarInt("EE_madeup"))
    {
        thread madeup_replaces();
        if(level.B2EE_SUPER_TIMING)
        {
            thread super_replaces();
        }
    }
    thread run_anticheat();
    thread setup_start_data();
    thread on_player_connect();
    thread upgrade_dvars();
    thread setup_splits_and_labels();
    thread game_over_wait();
    thread fov_clamp();
    if(is_victis_map()) thread ee_side_reset();

    if(level.B2EE_STATS_ACTIVE && !level.B2EE_SUPER_PAUSED) thread stats_tracking();
    thread post_init();
    thread b2ee_main_loop();
}

post_init()
{
    flag_wait("initial_blackscreen_passed");

    thread handle_chat_commands();
}

init_b2ee_config()
{
    init_default_config();
    if(fs_testfile(CFG_FILE))
        read_config();  //read cfg file if exists
    else
        write_config(); //create default cfg file
    load_colors();

    level.B2EE_HUD = int(level.B2EE_CFG["hud_timer"]);
    level.B2EE_SPLIT_NUM = 0;
    level.B2EE_Y_OFFSET = -34;
    level.B2EE_Y_MAP_OFFSET["zm_prison"] = 16;
    level.B2EE_Y_MAP_OFFSET["zm_tomb"] = 76;
    level.B2EE_STATS_ACTIVE = int(level.B2EE_CFG["show_stats"]);
    level.B2EE_SUPER_TIMING = int(level.B2EE_CFG["super_timing"]) && is_victis_map();
    level.B2EE_SUPER_PAUSED = int(level.B2EE_CFG["super_timing"]) && !is_victis_map(); //wrong map mid super run: leave run untouched
    if(isdefined(level.B2EE_Y_MAP_OFFSET[level.script])) level.B2EE_Y_OFFSET = level.B2EE_Y_MAP_OFFSET[level.script];
}

init_b2ee_flags()
{
    flag_init("timer_end");
    flag_init("timer_start");
}

init_b2ee_dvars()
{
    set_dvar_if_unset("EE_madeup", 1);
    set_dvar_if_unset("EE_anticheat", 1);
}

setup_start_data()
{
    level.timing_offset = 0;
    level.non_first_super_map = false;
    flag_wait("initial_players_connected");
    level.non_first_super_map = level.B2EE_SUPER_TIMING && (is_die_rise() || is_buried()) && fs_testfile(SUPER_TIME_FILE);

    if(level.non_first_super_map)
    {
        //super timing, don't reset time
        FS_READ_CLOSE(SUPER_TIME_FILE, time);
        level.timing_offset = int(time);
    }
    else
    {
        //regular timing
        if(is_tranzit() && level.B2EE_SUPER_TIMING && fs_testfile(SUPER_TIME_FILE)) fs_remove(SUPER_TIME_FILE);
    }
}

b2ee_main_loop()
{
    timer_start_wait();
    if(level.B2EE_SUPER_PAUSED) return;
    level.B2EE_SPLIT = [];

    if((level.B2EE_HUD) && level.non_first_super_map)
    {
        level.B2EE_SUPER_HUD = spawnstruct();
        level.B2EE_SUPER_HUD thread super_timer();
    }

    for(split = 0; split < level.B2EE_SPLIT_LIST.size; split++)
    {
        level.B2EE_SPLIT[split] = spawnstruct();
        level.B2EE_SPLIT[split] process_split();
        wait 0.05;
    }

    flag_set("timer_end");
    if(level.B2EE_SUPER_TIMING)
    {
        // Save the exact final split time, not the time after the loop's wait.
        FS_WRITE_CLOSE(SUPER_TIME_FILE, "" + level.B2EE_FINAL_TIME);
    }
}

on_player_connect()
{
    level endon("game_ended");
    while(true)
    {
        level waittill("connected", player);
        player thread on_player_spawned();
        if(player speedometer_enabled()) player thread speedometer();
    }
}

on_player_spawned()
{
    self waittill("spawned_player");
    if(is_victis_map()) self thread upgrades_bank();
    self thread setup_print();
    wait 2.6;
    self thread welcome_prints();
}

/*
 ************************************************************************************************************
 ************************************************* WELCOME **************************************************
 ************************************************************************************************************
 The lines a player sees after spawning: version, session, connection and graphic content
*/

welcome_prints()
{
    self endon("disconnect");

    print_scheduler(str_format("B2^1EE^7 PATCH ^1V%s^7", B2EE_VER), self);
    wait 0.75;
    print_scheduler(compose_welcome_print(), self);
    wait 0.75;
    print_scheduler(str_format("Source: ^1%s", GIT_LINK), self);
    if(level.B2EE_SUPER_PAUSED) print_scheduler("^1Super mode active^7 - timer not started", self);
}

// Run setup at spawn, before the intro, as one line so the intro stays within the 4 lines the feed shows
setup_print()
{
    madeup_players = 0;
    if(isdefined(level.starting_player_count)) madeup_players = level.starting_player_count;
    text = setup_text(level.script, madeup_players, getdvarint("EE_madeup"), level.B2EE_SUPER_TIMING, int(level.B2EE_CFG["super_2emp"]));
    if(text != "") print_scheduler(text, self);
}

// Order: madeup EE mod, Super timing, 2 EMP. "" when none applies, pipes only between parts that show.
// Madeup mod runs for TranZit solo, Die Rise 1 to 3 players, Buried 1 and 2 (3 players run vanilla like 4).
// 2 EMP only applies to Super on solo TranZit with madeup on
setup_text(map, players, madeup, super_timing, two_emp_setting)
{
    parts = [];
    if(madeup && players > 0 && ((map == "zm_transit" && players == 1) || (map == "zm_highrise" && players <= 3) || (map == "zm_buried" && players <= 2)))
    {
        size = "Solo";
        if(players > 1) size = players + "p";
        parts[parts.size] = str_format("^1%s^7 EE mod", size);
    }
    if(super_timing)
    {
        parts[parts.size] = "^1Super^7 EE timing";
        if(map == "zm_transit" && players == 1 && madeup && two_emp_setting) parts[parts.size] = "^52 EMP"; //turquoise tail, always last
    }
    text = "";
    for(i = 0; i < parts.size; i++)
    {
        if(i > 0) text += "^7 | ";
        text += parts[i];
    }
    return text;
}

compose_welcome_print()
{
    session = S_SOLO;
    if(sessionmodeisprivate()) session = S_PRIVATE;
    connection = S_OFFLINE;
    if(IS_ONLINE_GAME) connection = S_ONLINE;
    gc = S_UNRESTRICTED_GC;
    if(!is_mature()) gc = S_RESTRICTED_GC;
    return str_format("%s | %s^7 | %s^7 | %s^7", S_PLUTONIUM, session, connection, gc);
}

/*
 ************************************************************************************************************
 ************************************************** CONFIG **************************************************
 ************************************************************************************************************
 B2EE.cfg: defaults, reading and writing settings
*/

init_default_config()
{
    level.B2EE_CFG = [];
    level.B2EE_CFG["hud_timer"]         = 1;
    level.B2EE_CFG["show_stats"]        = 0;

    level.B2EE_CFG["super_timing"]      = 0;
    level.B2EE_CFG["super_2emp"]        = 1;

    level.B2EE_CFG["color_per_map"]     = 0;
    defaults = color_defaults();
    foreach(slot in getarraykeys(defaults))
        level.B2EE_CFG[COLOR_CFG_PREFIX + slot] = defaults[slot];
}

read_config()
{
    config_handle = fs_fopen(CFG_FILE, "read");
    settings = fs_read(config_handle);

    foreach(setting in strtok(settings, "\n"))
    {
        split = strtok(setting, "=");
        level.B2EE_CFG[split[0]] = split[1];
    }

    fs_fclose(config_handle);
}

write_config()
{
    data = "";

    foreach(setting in getarraykeys(level.B2EE_CFG))
    {
        data += setting + "=" + level.B2EE_CFG[setting] + "\n";
    }

    fs_remove(CFG_FILE);
    FS_WRITE_CLOSE(CFG_FILE, data);
}

toggle_cfg_setting(key)
{
    new_val = !int(level.B2EE_CFG[key]);
    level.B2EE_CFG[key] = new_val;
    write_config();
    return new_val;
}

write_cfg_setting(setting, key)
{
    level.B2EE_CFG[setting] = key;
    write_config();
}

/*
 ************************************************************************************************************
 ********************************************** CHAT COMMANDS ***********************************************
 ************************************************************************************************************
 The command registry and one callback per chat command
*/

handle_chat_commands()
{
    init_chat_commands();
    onchatmessage_callback(::chat_message);
    level thread b2_chat_watcher();
}

chat_message(key, value, player)
{
    args = strtok(tolower(key + " " + value), " ");
    if(!args.size || !isdefined(level.B2EE_CHAT[args[0]])) return;

    cmd = level.B2EE_CHAT[args[0]];
    if(cmd.host_only && !player ishost())
    {
        print_scheduler("Host only command, type ^3help", player);
        return;
    }
    player [[cmd.callback]](args);
}

// Chat callbacks run on the player who typed the command, args[0] is the command
init_chat_commands()
{
    level.B2EE_CHAT = [];
    level.B2EE_CHAT_LIST = [];
    //                 NAME            CALLBACK          HOST ONLY  USAGE                                                                  ALIASES
    register_b2ee_chat("help",         ::chat_help,      false,     array("help [command]: list commands, or how to use one"),             array("commands"));
    register_b2ee_chat("speed",        ::chat_speed,     false,     array("speed [0|1]: your speedometer, toggle or set"));
    register_b2ee_chat("fridge",       ::chat_fridge,    false,     array("fridge <weapon>: your fridge weapon, applies on restart"));
    register_b2ee_chat("color",        ::chat_color,     true,      array("color [slot] [r g b [a] | #rrggbb[aa] | reset] (0-255)", "color reset, color map. Slots: split splitdone time timedone speedlow speedmid speedhigh"));
    register_b2ee_chat("timer",        ::chat_timer,     true,      array("timer: split timer on/off, applies on restart"));
    register_b2ee_chat("stats",        ::chat_stats,     true,      array("stats: restart and completion counts on/off, applies on restart"));
    register_b2ee_chat("super",        ::chat_super,     true,      array("super: Super EE timing on/off, applies on restart"));
    register_b2ee_chat("2emp",         ::chat_2emp,      true,      array("2emp: Super TranZit needs 2 EMPs instead of 4"));
    register_b2ee_chat("madeup",       ::chat_madeup,    true,      array("madeup: madeup scripts on/off, applies on restart"));
    register_b2ee_chat("anticheat",    ::chat_anticheat, true,      array("anticheat: dvar checks on/off, applies on restart"));
    register_b2ee_chat("restore",      ::chat_restore,   true,      array("restore: settings back to default, keeps speedometer, fridge, super and 2emp"));
    register_b2ee_chat("restart",      ::chat_restart,   true,      array("restart (r): restart the map"),                                 array("r", "fast_restart"));
}

// Host only unless host_only is false
register_b2ee_chat(name, callback, host_only, usage, aliases)
{
    cmd = spawnstruct();
    cmd.name = name;
    cmd.callback = callback;
    cmd.host_only = !isdefined(host_only) || host_only;
    cmd.usage = usage;
    level.B2EE_CHAT[name] = cmd;
    level.B2EE_CHAT_LIST[level.B2EE_CHAT_LIST.size] = cmd;
    if(!isdefined(aliases)) return;
    foreach(alias in aliases)
        level.B2EE_CHAT[alias] = cmd;
}

print_usage(name)
{
    foreach(line in level.B2EE_CHAT[name].usage)
        print_scheduler(str_format("Usage: ^3%s", line), self);
}

// help: the commands this player can use. help <command>: how to use it.
chat_help(args)
{
    if(isdefined(args[1]))
    {
        if(!isdefined(level.B2EE_CHAT[args[1]]))
        {
            print_scheduler(str_format("Unknown command ^3%s^7, type ^3help", args[1]), self);
            return;
        }
        cmd = level.B2EE_CHAT[args[1]];
        self print_usage(cmd.name);
        if(cmd.host_only && !self ishost()) print_scheduler("Host only", self);
        return;
    }

    everyone = "";
    host = "";
    foreach(cmd in level.B2EE_CHAT_LIST)
    {
        if(cmd.host_only) host += " " + cmd.name;
        else everyone += " " + cmd.name;
    }
    print_scheduler(str_format("Commands:^3%s", everyone), self);
    if(self ishost()) print_scheduler(str_format("Host:^3%s", host), self);
    print_scheduler("^3help <command>^7 for how to use one", self);
}

status_txt(status)
{
    return status ? "^2enabled" : "^1disabled";
}

toggle_dvar(dvar)
{
    status = !getdvarint(dvar);
    setdvar(dvar, status);
    return status;
}

chat_anticheat(args)
{
    print_scheduler(str_format("Anticheat %s", status_txt(toggle_dvar("EE_anticheat"))));
}

chat_madeup(args)
{
    print_scheduler(str_format("Madeup scripts %s", status_txt(toggle_dvar("EE_madeup"))));
}

chat_super(args)
{
    print_scheduler(str_format("Super timing %s", status_txt(toggle_cfg_setting("super_timing"))));
}

// Super TranZit Richtofen EMP: 2 lamp posts instead of 4. Read live by the Super copy of richtofen_sidequest_c,
// which is only installed on solo TranZit loaded with Super timing and madeup on.
chat_2emp(args)
{
    print_scheduler(str_format("Super TranZit 2 EMPs %s", status_txt(toggle_cfg_setting("super_2emp"))));
    if(!level.B2EE_SUPER_TIMING || !is_tranzit() || !getdvarint("EE_madeup")) print_scheduler("Applies to solo TranZit loaded with ^3super^7 and ^3madeup^7 on");
}

chat_stats(args)
{
    print_scheduler(str_format("Display stats %s", status_txt(toggle_cfg_setting("show_stats"))));
}

chat_timer(args)
{
    print_scheduler(str_format("HUD Timer %s^7 - use ^3fast_restart", status_txt(toggle_cfg_setting("hud_timer"))));
}

// speed toggles, speed 0 or speed 1 sets. Saved per player.
chat_speed(args)
{
    status = !self speedometer_enabled();
    if(isdefined(args[1])) status = args[1] != "0";
    write_cfg_setting(SPEED_CFG_PREFIX + self.name, status);

    self notify("kill_speedometer");
    if(isdefined(self.speedometer)) self.speedometer destroy();
    if(status) self thread speedometer();

    print_scheduler(str_format("Speedometer %s", status_txt(status)), self);
}

// Host settings back to default. Kept: every player's own speedometer and fridge keys (each has a command for them)
// and the Super settings, timing and 2 EMPs (changing them between maps would break a Super run in progress).
// Stats and the saved Super time live in their own files and are never touched, only their display setting resets.
chat_restore(args)
{
    kept = [];
    foreach(key in getarraykeys(level.B2EE_CFG))
    {
        if(restore_keeps(key)) kept[key] = level.B2EE_CFG[key];
    }
    restart_needed = int(level.B2EE_CFG["hud_timer"]) != 1 || int(level.B2EE_CFG["show_stats"]) != 0 || !getdvarint("EE_madeup") || !getdvarint("EE_anticheat");

    init_default_config();
    foreach(key in getarraykeys(kept))
        level.B2EE_CFG[key] = kept[key];
    write_config();
    setdvar("EE_madeup", 1);
    setdvar("EE_anticheat", 1);

    // Colors apply at once, the rest when the map restarts
    load_colors();
    apply_colors();

    print_scheduler("Settings restored to default, speedometer, fridge, super and 2emp kept", self);
    if(restart_needed) print_scheduler("Timer, stats, madeup and anticheat apply after ^3restart", self);
}

restore_keeps(key)
{
    if(key == "super_timing" || key == "super_2emp") return true;
    if(issubstr(key, "_fridge_")) return true;
    prefix = SPEED_CFG_PREFIX;
    return key.size > prefix.size && getsubstr(key, 0, prefix.size) == prefix;
}

// color: current values. color reset: every slot to default. color <slot>: that slot.
// color <slot> <r> <g> <b> [a] or #rrggbb[aa]: set, alpha kept when left out. color <slot> reset: that slot to default.
// color map: colors shared by every map, or saved per map (a map with none saved shows the shared ones).
// Numbers below 0 become 0, above 255 become 255. Anything malformed changes nothing.
chat_color(args)
{
    if(args.size == 1)
    {
        print_scheduler(str_format("Colors: %s", color_scope_text()), self);
        print_scheduler(str_format("split %s  splitdone %s  time %s  timedone %s", color_hex_text("split"), color_hex_text("splitdone"), color_hex_text("time"), color_hex_text("timedone")), self);
        print_scheduler(str_format("speedlow %s  speedmid %s  speedhigh %s", color_hex_text("speedlow"), color_hex_text("speedmid"), color_hex_text("speedhigh")), self);
        return;
    }

    if(args[1] == "map" && args.size == 2)
    {
        level.B2EE_CFG["color_per_map"] = !int(level.B2EE_CFG["color_per_map"]);
        save_colors();
        print_scheduler(str_format("Colors: %s", color_scope_text()), self);
        return;
    }

    if(args[1] == "reset")
    {
        if(args.size != 2)
        {
            self print_usage("color");
            return;
        }
        defaults = color_defaults();
        foreach(slot in getarraykeys(defaults))
            level.B2EE_CFG[color_key(slot)] = defaults[slot];
        save_colors();
        print_scheduler(str_format("Colors reset (%s)", color_scope_text()), self);
        return;
    }

    slot = args[1];
    if(!isdefined(level.B2EE_COLOR[slot]))
    {
        print_scheduler(str_format("Color: unknown slot ^3%s^7, use split, splitdone, time, timedone, speedlow, speedmid, speedhigh", slot), self);
        return;
    }

    if(args.size == 2)
    {
        c = level.B2EE_COLOR[slot];
        print_scheduler(str_format("%s %s (%s,%s,%s,%s, %s)", slot, color_hex_text(slot), c[0], c[1], c[2], c[3], color_scope_text()), self);
        return;
    }

    if(args.size == 3 && args[2] == "reset")
    {
        defaults = color_defaults();
        level.B2EE_CFG[color_key(slot)] = defaults[slot];
        save_colors();
        print_scheduler(str_format("%s reset to %s", slot, color_hex_text(slot)), self);
        return;
    }

    tokens = [];
    for(i = 2; i < args.size; i++)
    {
        foreach(token in strtok(args[i], ","))
            tokens[tokens.size] = token;
    }

    values = parse_color(tokens);
    if(!isdefined(values))
    {
        print_scheduler("Color: bad value", self);
        self print_usage("color");
        return;
    }
    if(values.size == 3) values[3] = level.B2EE_COLOR[slot][3];

    level.B2EE_CFG[color_key(slot)] = values[0] + "," + values[1] + "," + values[2] + "," + values[3];
    save_colors();
    print_scheduler(str_format("%s set to %s", slot, color_hex_text(slot)), self);
}

chat_fridge(args)
{
    if(!isdefined(args[1]))
    {
        self print_usage("fridge");
        return;
    }

    gun = args[1];
    result = fridge_validation_error(gun);
    if(result != "")
    {
        print_scheduler(str_format("Fridge: %s", result), self);
        return;
    }

    map = level.script;
    map_name = get_map_name();
    if(int(level.B2EE_CFG["super_timing"]))
    {
        map = "super";
        map_name = "Super";
    }
    write_cfg_setting(map + "_fridge_" + self.name, gun);
    print_scheduler(str_format("Set [%s] fridge: ^3%s", map_name, gun), self);
}

chat_restart(args)
{
    map_restart();
}

/*
 ************************************************************************************************************
 ************************************************** SPLITS **************************************************
 ************************************************************************************************************
 Timer start, split lists and labels, branch sides and what each split waits for
*/

setup_splits_and_labels()
{
    flag_wait("initial_players_connected");

    // ====== Split Name Labels ======

    // Tranzit
    level.B2EE_LABELS["jetgun_power_off"] = "Jetgun/Power off";
    level.B2EE_LABELS["turbines"] = "Turbines";
    level.B2EE_LABELS["tower"] = "Tower";
    level.B2EE_LABELS["EMP"] = "Lights";

    // Die Rise
    level.B2EE_LABELS["highrise_symbols"] = "Symbols";
    level.B2EE_LABELS["highrise_perks"] = "High Maintenance";

    // Mob of the Dead
    level.B2EE_LABELS["dryer"] = "Dryer";
    level.B2EE_LABELS["gondola_1"] = "Gondola I";
    level.B2EE_LABELS["gondola_2"] = "Gondola II";
    level.B2EE_LABELS["gondola_3"] = "Gondola III";
    level.B2EE_LABELS["plane_1"] = "Plane I";
    level.B2EE_LABELS["plane_2"] = "Plane II";
    level.B2EE_LABELS["plane_3"] = "Plane III";
    level.B2EE_LABELS["codes"] = "Codes";
    level.B2EE_LABELS["headphones"] = "Headphones";
    level.B2EE_LABELS["fight"] = "Showdown";

    // Buried
    level.B2EE_LABELS["boxhit"] = "Boxhit";
    level.B2EE_LABELS["ghosts"] = "Ghosts";
    level.B2EE_LABELS["cipher"] = "Cipher";
    level.B2EE_LABELS["time_travel"] = "Time Travel";
    level.B2EE_LABELS["bells"] = "Bells";
    level.B2EE_LABELS["levers"] = "Levers";
    level.B2EE_LABELS["sharpshooter"] = "Sharpshooter";
    level.B2EE_LABELS["mined_games"] = "Mined Games";

    // Origins
    level.B2EE_LABELS["NML"] = "NML";
    level.B2EE_LABELS["boxes"] = "Boxes";
    level.B2EE_LABELS["staff_1"] = "Staff I";
    level.B2EE_LABELS["staff_2"] = "Staff II";
    level.B2EE_LABELS["staff_3"] = "Staff III";
    level.B2EE_LABELS["staff_4"] = "Staff IV";
    level.B2EE_LABELS["AFD"] = "AFD";
    level.B2EE_LABELS["rain_fire"] = "Rain Fire";
    level.B2EE_LABELS["freedom"] = "Freedom";

    // ====== Split Lists ======

    splits = [];
    splits["zm_transit"] = strtok("jetgun_power_off|branch", "|");
    splits["zm_highrise"] = strtok("highrise_symbols|highrise_perks", "|");

    if(IS_SOLO)
    {
        splits["zm_prison"] = strtok("dryer|gondola_1|plane_1|gondola_2|plane_2|gondola_3|plane_3|codes|headphones", "|");
        splits["zm_buried"] = strtok("boxhit|ghosts|cipher|time_travel|branch|sharpshooter", "|");
        splits["zm_tomb"] = strtok("NML|boxes|staff_1|staff_2|staff_3|staff_4|AFD|rain_fire|freedom", "|");
    }
    else
    {
        splits["zm_prison"] = strtok("plane_1|plane_2|plane_3|codes|fight", "|");
        splits["zm_buried"] = strtok("cipher|time_travel|branch|sharpshooter", "|");
        splits["zm_tomb"] = strtok("boxes|AFD|freedom", "|");
    }

    if(level.B2EE_SUPER_TIMING)
    {
        splits["zm_buried"][splits["zm_buried"].size] = "mined_games";
    }

    level.B2EE_SPLIT_LIST = splits[level.script];

    // ====== Branch Splits (replace "branch" once the side is known) ======

    level.B2EE_BRANCH_SPLITS = [];
    level.B2EE_BRANCH_SPLITS["zm_transit"] = [];
    level.B2EE_BRANCH_SPLITS["zm_buried"] = [];
    level.B2EE_BRANCH_SPLITS["zm_transit"]["richtofen"] = array("tower", "EMP");
    level.B2EE_BRANCH_SPLITS["zm_transit"]["maxis"] = array("turbines");
    level.B2EE_BRANCH_SPLITS["zm_buried"]["richtofen"] = array("levers");
    level.B2EE_BRANCH_SPLITS["zm_buried"]["maxis"] = array("bells");

    if(is_buried()) level thread buried_side_watch();
}

timer_start_wait()
{
    level thread game_start_check();
    if(is_mob()) level thread mob_start_check();
    flag_wait("timer_start");
}

game_start_check()
{
    flag_wait("initial_blackscreen_passed");

    if(!isdefined(level.B2EE_START_TIME))
    {
        level.B2EE_START_TIME = gettime();
        flag_set("timer_start");
    }
}

// Afterlife unfreeze: freezecontrols(0) lands 1.5 s after "player_fake_corpse_created" (afterlife_laststand).
// First player to fire starts the timer, unless game_start_check did.
mob_start_check()
{
    flag_wait("initial_players_connected");

    foreach(ghost in getplayers())
        ghost thread mob_afterlife_unfreeze_wait();
}

mob_afterlife_unfreeze_wait()
{
    self endon("disconnect");
    self waittill("player_fake_corpse_created");
    wait 1.5;

    if(!isdefined(level.B2EE_START_TIME))
    {
        level.B2EE_START_TIME = gettime();
        flag_set("timer_start");
    }
}

process_split()
{
    self.split_index = level.B2EE_SPLIT_NUM;
    if(level.B2EE_SPLIT_LIST[self.split_index] == "branch") level waittill("b2ee_side_set");
    self.split_id = level.B2EE_SPLIT_LIST[self.split_index];

    if(level.B2EE_HUD)
    {
        self.split_label = level.B2EE_LABELS[self.split_id];
        self draw_client_split(self.split_index);
        self thread split_refresh();
    }

    wait_for_split(self.split_id);

    // capture once on completion, authoritative time
    self.completed_time = gettime() - level.B2EE_START_TIME;
    if(self.split_id == "jetgun_power_off") self.split_label = tranzit_side_label();
    level.B2EE_SPLIT_NUM++;
    if(level.B2EE_SPLIT_NUM == level.B2EE_SPLIT_LIST.size) level.B2EE_FINAL_TIME = self.completed_time + level.timing_offset;
    if(level.B2EE_HUD)
    {
        self.label_hud setTextUnlimited(self.split_label); //Tranzit branch renames its split
        self.timer.x = label_time_x(self.split_label);
        self update_split_hud(self.completed_time);
        self.label_hud set_hud_color("splitdone");
        self.timer set_hud_color("timedone");
    }
}

split_refresh()
{
    while(!flag("game_over"))
    {
        // Split event owns final time
        if(isdefined(self.completed_time)) break;
        self update_split_hud(gettime() - level.B2EE_START_TIME);
        wait 0.05;
    }
}

//Branch maps: the side's splits replace the "branch" placeholder in the split list
set_side(side)
{
    level.B2EE_SIDE = side;
    splits = [];
    foreach(split in level.B2EE_SPLIT_LIST)
    {
        if(split == "branch") splits = combinearrays(splits, level.B2EE_BRANCH_SPLITS[level.script][side]);
        else splits[splits.size] = split;
    }
    level.B2EE_SPLIT_LIST = splits;
    level notify("b2ee_side_set");
}

//The TranZit side is picked by the first split, which is named after it
tranzit_side_label()
{
    if(level.B2EE_SIDE == "richtofen") return "Jetgun";
    return "Power off";
}

//The Buried side is locked when a tower is built
buried_side_watch()
{
    flag_wait_any("sq_is_max_tower_built", "sq_is_ric_tower_built");
    if(flag("sq_is_max_tower_built")) set_side("maxis");
    else set_side("richtofen");
}

wait_for_split(split)
{
    switch (split)
    {
        //Tranzit
        case "jetgun_power_off":
            level waittill("power_event_complete");
            waittillframeend;
            split = false;

            while(!split)
            {
                if( level.sq_progress["rich"]["A_jetgun_built"] > 0 )
                {
                    split = true;
                    set_side("richtofen");
                    continue;
                }

                if( level.power_event_in_progress )
                {
                    split = true;
                    set_side("maxis");
                    continue;
                }

                poll_frame();
            }
            break;

        case "tower":
            waittillframeend;
            while(level.sq_progress["rich"]["A_jetgun_tower"] == 0) poll_frame();
            break;

        case "EMP":
            waittillframeend;
            while(level.sq_progress["rich"]["FINISHED"] == 0) poll_frame();
            break;

        case "turbines":
            waittillframeend;
            while(level.sq_progress["maxis"]["FINISHED"] == 0) poll_frame();
            break;

        //Die Rise
        case "highrise_symbols":
            flag_wait("sq_atd_drg_puzzle_complete");
            break;

        case "highrise_perks":
            level waittill("sq_fireball_hit_player");
            break;

        //Mob
        case "dryer":
            flag_wait("dryer_cycle_active");
            break;

        case "gondola_1":
        case "gondola_2":
        case "gondola_3":
            flag_wait("gondola_initialized");
            flag_wait("gondola_in_motion");
            break;

        case "plane_1":
        case "plane_2":
        case "plane_3":
            flag_waitopen("plane_boarded");
            flag_wait("plane_boarded");
            break;

        case "codes":
            level waittill_multiple("nixie_final_" + 386, "nixie_final_" + 481, "nixie_final_" + 101, "nixie_final_" + 872);
            break;

        case "headphones":
            wait 10;
            waittillframeend;
            while( isdefined(level.m_headphones) ) poll_frame();
            break;

        case "fight":
            level waittill("showdown_over");
            wait 2;
            break;

        //Buried
        case "boxhit":
            flag_wait("chest_has_been_used");
            break;

        case "ghosts":
            flag_wait("spawn_ghosts");
            break;

        case "cipher":
            wait_for_buildable("buried_sq_oillamp");
            break;

        case "time_travel":
        waittillframeend;
        while(!flag("sq_tpo_special_round_active") && !flag("sq_wisp_saved_with_time_bomb")) poll_frame();
            break;

        //Buried Maxis, stage ip
        case "bells":
            flag_wait("sq_ip_puzzle_complete");
            break;

        //Buried Richtofen, stage ip: every maze lever pulled once, right or wrong
        case "levers":
            lever_count = getstructarray("sq_maze_lever", "targetname").size;
            waittillframeend;
            while(!isdefined(level.sq_ml_curr_lever) || level.sq_ml_curr_lever < lever_count) poll_frame();
            break;

        case "sharpshooter":
            level waittill_any("sq_richtofen_complete", "sq_maxis_complete");
            break;

        case "mined_games":
            level waittill_any("end_game_reward_starts_maxis", "end_game_reward_starts_richtofen");
            break;

        //Origins
        case "NML":
            flag_wait("activate_zone_nml");
            break;

        case "boxes":
            waittillframeend;
            while(level._challenges.s_team.n_completed < 1) poll_frame();
            break;

        case "staff_1":
        case "staff_2":
        case "staff_3":
        case "staff_4":
            curr = level.n_staffs_crafted;
            waittillframeend;
            while(curr == level.n_staffs_crafted && level.n_staffs_crafted < 4) poll_frame();
            break;

        case "rain_fire":
            flag_wait("ee_mech_zombie_hole_opened");
            break;

        case "AFD":
            flag_wait("ee_all_staffs_placed");
            break;

        case "freedom":
            flag_wait("ee_samantha_released");
            level waittill("end_game");
            break;
    }
}

//Polled splits are checked at the end of the server frame, removing frame variability
poll_frame()
{
    wait 0.05;
    waittillframeend;
}

game_over_wait()
{
    flag_init("game_over");
    level waittill("end_game");
    wait 0.1; // dont conflict with origins/mob coop ending
    flag_set("game_over");
}

/*
 ************************************************************************************************************
 *************************************************** HUD ****************************************************
 ************************************************************************************************************
 Split rows, the Super total row and the speedometer
*/

super_timer()
{
    self.label_hud = newhudelem();
    self.label_hud draw_split_element(TIMER_X_OFFSET, SUPER_Y_INCREMENT, "split");
    self.label_hud setTextUnlimited("Total");
    self.timer = newhudelem();
    self.timer draw_split_element(label_time_x("Total"), SUPER_Y_INCREMENT, "time");

    flag_wait("timer_start");
    while(!flag("game_over"))
    {
        time = level.timing_offset + gettime() - level.B2EE_START_TIME;
        if(isdefined(level.B2EE_FINAL_TIME)) time = level.B2EE_FINAL_TIME;
        self.timer setTextUnlimited(game_time_string(time));
        if(isdefined(level.B2EE_FINAL_TIME)) break;
        wait 0.05;
    }
    if(is_buried() && isdefined(level.B2EE_FINAL_TIME)) self.timer set_hud_color("timedone");
}

update_split_hud( time )
{
    self.timer setTextUnlimited(game_time_string(time));
}

// Name and time are separate elements so each keeps its own color
draw_client_split( index )
{
    y = level.B2EE_Y_OFFSET + (index * TIMER_Y_INCREMENT);
    self.label_hud = newhudelem();
    self.label_hud draw_split_element(TIMER_X_OFFSET, y, "split");
    self.label_hud settext(self.split_label);
    self.timer = newhudelem();
    self.timer draw_split_element(label_time_x(self.split_label), y, "time");
}

draw_split_element( x, y, color_slot )
{
    self.foreground = 1; // drawn in the top pass, over end_game's foreground black background (_zm.gsc player_intermission, sort 100)
    self.sort = HUD_SORT;
    self.alignx = "left";
    self.aligny = "top";
    self.horzalign = "user_left"; // user_left respects aspect ratio
    self.vertalign = "top";
    self.x = x;
    self.y = y;
    self.fontscale = TIMER_FONT_SCALE;
    self.hidewheninmenu = 0;
    self set_hud_color(color_slot);
}

// Places the time right after its label, using the font's letter widths
label_time_x(label)
{
    if(!isdefined(level.B2EE_GLYPH_DX))
    {
        level.B2EE_GLYPH_DX = [];
        dx = strtok(GLYPH_DX, ",");
        for(i = 0; i < dx.size; i++)
            level.B2EE_GLYPH_DX[getsubstr(GLYPH_CHARS, i, i + 1)] = int(dx[i]);
    }

    width = 0;
    for(i = 0; i < label.size; i++)
    {
        glyph = level.B2EE_GLYPH_DX[label[i]];
        if(!isdefined(glyph)) glyph = 17;
        width += glyph;
    }
    return TIMER_X_OFFSET + (width * TIMER_FONT_SCALE * 12 / 48) + TIMER_LABEL_GAP;
}

game_time_string(time)
{
    total_sec = int(time / 1000);
    mn = int(total_sec / 60);   //minutes
    se = int(total_sec % 60);   //seconds
    ce = (time % 1000) / 10;    //centiseconds

    time_string = "";
    time_string += (mn > 9) ? int(mn)       : "0" + int(mn);
    time_string += (se > 9) ? ":" + se      : ":0" + se;
    time_string += (ce > 9) ? "." + int(ce) : ".0" + int(ce);

    return time_string;
}

// Off only when this player's cfg key says so
speedometer_enabled()
{
    key = SPEED_CFG_PREFIX + self.name;
    return !isdefined(level.B2EE_CFG[key]) || int(level.B2EE_CFG[key]);
}

speedometer()
{
    self endon("disconnect");
    self endon("kill_speedometer");
    flag_wait("timer_start");

    self.speedometer = createfontstring("default" , 1.4);
    self.speedometer.alpha = 0.8;
    self.speedometer.hidewheninmenu = 1;
    self.speedometer setpoint("CENTER", "CENTER", 0, 190);

    while (true)
    {
        self set_speedometer_color();
        wait 0.05;
    }
}

set_speedometer_color()
{
    velocity = int(length(self getvelocity() * (1, 1, 0))); //ignore vertical velocity
    self.speedometer setValue(velocity);

    if(isdefined( self.afterlife ) && self.afterlife )
    {
        self.speedometer.color = (0.6, 1.0, 1.0);      //pale cyan
        self.speedometer.glowcolor = (0.3, 0.8, 1.0);  //cyan glow
        return;
    }

    //Speed range for color gradient
    if(self hasperk("specialty_longersprint"))
    {
        min_speed = 310.0;
        max_speed = 390.0;
    }
    else
    {
        min_speed = 260.0;
        max_speed = 350.0;
    }

    //clamp value 0-1
    ratio = (velocity - min_speed) / (max_speed - min_speed);
    ratio = max(0, min(1, ratio));

    //low -> mid -> high color slots, glow 0.7 x the color
    if (ratio < 0.5)
    {
        from = "speedlow";
        to = "speedmid";
        rt = ratio / 0.5;
    }
    else
    {
        from = "speedmid";
        to = "speedhigh";
        rt = (ratio - 0.5) / 0.5;
    }
    color = color_vector(from) + (color_vector(to) - color_vector(from)) * rt;
    self.speedometer.color = color;
    self.speedometer.glowcolor = color * 0.7;
    self.speedometer.alpha = color_alpha(from) + (color_alpha(to) - color_alpha(from)) * rt;
}

/*
 ************************************************************************************************************
 ************************************************ HUD COLORS ************************************************
 ************************************************************************************************************
 The color command: saved slot colors, chat input parsing, applying colors to the HUD
*/

// The cfg key a slot is read from and saved to: color_<slot>, or color_<map>_<slot> with colors per map
color_key(slot)
{
    if(isdefined(level.B2EE_CFG["color_per_map"]) && int(level.B2EE_CFG["color_per_map"])) return COLOR_CFG_PREFIX + level.script + "_" + slot;
    return COLOR_CFG_PREFIX + slot;
}

color_scope_text()
{
    if(color_key("split") == COLOR_CFG_PREFIX + "split") return "map wide";
    return str_format("per map (%s)", get_map_name());
}

// HUD colors as saved in the cfg: "r,g,b,a", each 0-255 (the HUD takes value / 255)
color_defaults()
{
    defaults = [];
    defaults["split"]     = "255,51,51,204";
    defaults["splitdone"] = "255,51,51,204";
    defaults["time"]      = "255,255,255,204";
    defaults["timedone"]  = "191,191,191,204";
    defaults["speedlow"]  = "153,255,153,204";
    defaults["speedmid"]  = "255,255,153,204";
    defaults["speedhigh"] = "255,51,0,204";
    return defaults;
}

// level.B2EE_COLOR[slot] = array(r, g, b, a) from the cfg. Per map, a slot this map has not saved shows the shared value.
// A saved value that is not four numbers 0-255 is replaced by the default.
load_colors()
{
    level.B2EE_COLOR = [];
    defaults = color_defaults();
    foreach(slot in getarraykeys(defaults))
    {
        key = color_key(slot);
        if(!isdefined(level.B2EE_CFG[key])) key = COLOR_CFG_PREFIX + slot;
        values = undefined;
        if(isdefined(level.B2EE_CFG[key])) values = parse_saved_color("" + level.B2EE_CFG[key]);
        if(!isdefined(values))
        {
            values = parse_saved_color(defaults[slot]);
            level.B2EE_CFG[key] = defaults[slot];
        }
        level.B2EE_COLOR[slot] = values;
    }
}

save_colors()
{
    write_config();
    load_colors();
    apply_colors();
}

parse_saved_color(text)
{
    parts = strtok(text, ",");
    if(parts.size != 4) return undefined;
    values = [];
    foreach(part in parts)
    {
        if(!is_digits(part) || part.size > 3 || int(part) > 255) return undefined;
        values[values.size] = int(part);
    }
    return values;
}

// Chat values: three or four numbers, or one #rrggbb / #rrggbbaa. Returns 3 or 4 values 0-255, undefined if malformed.
parse_color(tokens)
{
    if(tokens.size == 1 && tokens[0][0] == "#") return parse_hex_color(tokens[0]);
    if(tokens.size != 3 && tokens.size != 4) return undefined;

    values = [];
    foreach(token in tokens)
    {
        value = parse_color_number(token);
        if(!isdefined(value)) return undefined;
        values[values.size] = value;
    }
    return values;
}

// Digits with an optional leading minus. Negative becomes 0, above 255 becomes 255.
parse_color_number(token)
{
    negative = token[0] == "-";
    digits = token;
    if(negative) digits = getsubstr(token, 1);
    if(!is_digits(digits)) return undefined;
    if(negative) return 0;

    value = 0;
    for(i = 0; i < digits.size; i++)
    {
        value = value * 10 + char_index(DIGITS, digits[i]);
        if(value > 255) return 255;
    }
    return value;
}

// Chat is lowercased before it gets here, so only lowercase hex digits are checked
parse_hex_color(token)
{
    if(token.size != 7 && token.size != 9) return undefined;
    values = [];
    for(i = 1; i < token.size; i += 2)
    {
        high = char_index(HEX_DIGITS, token[i]);
        low = char_index(HEX_DIGITS, token[i + 1]);
        if(high < 0 || low < 0) return undefined;
        values[values.size] = high * 16 + low;
    }
    return values;
}

is_digits(text)
{
    if(text.size == 0) return false;
    for(i = 0; i < text.size; i++)
    {
        if(char_index(DIGITS, text[i]) < 0) return false;
    }
    return true;
}

char_index(chars, char)
{
    for(i = 0; i < chars.size; i++)
    {
        if(chars[i] == char) return i;
    }
    return -1;
}

color_hex_text(slot)
{
    text = "#";
    foreach(value in level.B2EE_COLOR[slot])
        text += getsubstr(HEX_DIGITS, int(value / 16), int(value / 16) + 1) + getsubstr(HEX_DIGITS, value % 16, value % 16 + 1);
    return text;
}

color_vector(slot)
{
    c = level.B2EE_COLOR[slot];
    return (c[0] / 255.0, c[1] / 255.0, c[2] / 255.0);
}

color_alpha(slot)
{
    return level.B2EE_COLOR[slot][3] / 255.0;
}

// self = a hud element
set_hud_color(slot)
{
    self.color = color_vector(slot);
    self.alpha = color_alpha(slot);
}

// Recolors every split row at once: rows done take the done slots
apply_colors()
{
    if(isdefined(level.B2EE_SPLIT))
    {
        foreach(split in level.B2EE_SPLIT)
        {
            if(!isdefined(split.label_hud)) continue;
            done = isdefined(split.completed_time);
            if(done)
            {
                split.label_hud set_hud_color("splitdone");
                split.timer set_hud_color("timedone");
            }
            else
            {
                split.label_hud set_hud_color("split");
                split.timer set_hud_color("time");
            }
        }
    }

    hud = level.B2EE_SUPER_HUD;
    if(isdefined(hud) && isdefined(hud.label_hud))
    {
        hud.label_hud set_hud_color("split");
        if(is_buried() && isdefined(level.B2EE_FINAL_TIME)) hud.timer set_hud_color("timedone");
        else hud.timer set_hud_color("time");
    }
}

/*
 ************************************************************************************************************
 ************************************************** STATS ***************************************************
 ************************************************************************************************************
 Restart and completion counts kept in B2EE.stats
*/

stats_tracking()
{
    //permanent stats
    init_stats();
    if(fs_testfile(STATS_FILE))
        read_stats();
    else
        write_stats();
    flag_wait("initial_players_connected");

    //session stats
    mode = level.script + "_";
    if(level.B2EE_SUPER_TIMING == 1) mode = "super_";
    restarts_string = mode + level.players.size + "p_restarts";
    completions_string = mode + level.players.size + "p_completions";
    set_dvar_if_unset(restarts_string, 0);
    set_dvar_if_unset(completions_string, 0);

    //dont track mid run super maps
    if(!level.B2EE_SUPER_TIMING || is_tranzit())
    {
        flag_wait("timer_start");
        level.B2EE_STATS[restarts_string] = int(level.B2EE_STATS[restarts_string]) + 1;
        setdvar(restarts_string, getdvarint(restarts_string) + 1);
        write_stats();
        wait 1; //wait for welcome message to fade
        print_scheduler(str_format("[Restarts] Total: %s Session: %s", level.B2EE_STATS[restarts_string], getdvarint(restarts_string)));
        print_scheduler(str_format("[Completions] Total: %s Session: %s", level.B2EE_STATS[completions_string], getdvarint(completions_string)));
    }

    //track completions
    flag_wait("timer_end");
    if(level.B2EE_SUPER_TIMING && (is_tranzit() || is_die_rise())) return;
    level.B2EE_STATS[completions_string] = int(level.B2EE_STATS[completions_string]) + 1;
    setdvar(completions_string, getdvarint(completions_string) + 1);
    write_stats();
}

init_stats()
{
    level.B2EE_STATS = [];

    foreach(map in array("zm_transit_", "zm_highrise_", "zm_prison_", "zm_buried_", "zm_tomb_", "super_"))
    {
        for(i = 4; i > 0; i--)
        {
            level.B2EE_STATS[map + i + "p_completions"] = 0;
            level.B2EE_STATS[map + i + "p_restarts"] = 0;
        }
    }
}

read_stats()
{
    stats_handle = fs_fopen(STATS_FILE, "read");
    stats = fs_read(stats_handle);
    tokens = strtok(stats, "\n");

    foreach(stat in tokens)
    {
        split = strtok(stat, "=");
        level.B2EE_STATS[split[0]] = split[1];
    }

    fs_fclose(stats_handle);
}

write_stats()
{
    data = "";
    foreach(stat in getarraykeys(level.B2EE_STATS))
        data += stat + "=" + level.B2EE_STATS[stat] + "\n";

    fs_remove(STATS_FILE);
    FS_WRITE_CLOSE(STATS_FILE, data);
}

/*
 ************************************************************************************************************
 ******************************************** DVARS / ANTICHEAT *********************************************
 ************************************************************************************************************
 Restricted dvars and the monitor that reports a change
*/

run_anticheat()
{
    wait 0.10;
    if(getDvarInt("EE_anticheat"))
    {
        level.B2EE_RESTRICTED_DVARS = [];
        flag_wait("initial_players_connected");

        //Range dvars
        add_restricted_dvar_range( "cg_fov", 65, 120, 90 );
        add_restricted_dvar_range( "cg_fov_default", 65, 120, 90 );
        add_restricted_dvar_range( "sv_clientFpsLimit", 20, 250, 90 );

        //Value dvars
        add_restricted_dvar_value( "bg_gravity", 800 );
        add_restricted_dvar_value( "cg_drawIdentifier", 1 );
        add_restricted_dvar_value( "cg_flashScriptHashes", 1 );
        add_restricted_dvar_value( "cg_fovmin", 10 );
        add_restricted_dvar_value( "cg_weaponCycleDelay", 0 );
        add_restricted_dvar_value( "cl_fix_25day_blackscreen", 0 );
        add_restricted_dvar_value( "g_fix_entity_leaks", 0 );
        add_restricted_dvar_value( "g_speed", 190 );
        add_restricted_dvar_value( "player_backSpeedScale", 0.7 );
        add_restricted_dvar_value( "player_sprintunlimited", 0 );
        add_restricted_dvar_value( "player_strafeSpeedScale", 0.8 );
        add_restricted_dvar_value( "snd_debug", 0 );
        add_restricted_dvar_value( "sv_cheats", 0 );

        //String dvars
        add_restricted_dvar_string( "snd_debug_alias_filter", "" );

        level thread dvar_monitor();

        flag_wait("timer_end");
        print_checksums();
    }
    else
    {
        setdvar("cg_flashScriptHashes", 0);
        setdvar("cg_drawIdentifier", 0);
        flag_wait("initial_blackscreen_passed");
        print_scheduler("Anticheat - ^1Disabled");
    }
}

dvar_monitor()
{
    level.B2EE_DVAR_WATERMARKS = [];
    onclientdvarchanged_callback(::client_dvar_changed);

    foreach(player in getplayers())
    {
        if(player ishost())
        {
            level.B2EE_HOST_NAME = player.name;
            ondvarchanged_callback(::host_dvar_changed);
            level thread b2_dvar_watcher();
        }
        else
        {
            player thread player_dvar_monitor();
        }
    }
}

player_dvar_monitor()
{
    self endon("disconnect");
    whitelist = strtok("sv_cheats|cg_fov|cg_fovscale|cg_fovmin|com_maxfps|cg_debuginfocorneroffset|cg_flashscripthashes|cg_drawidentifier|r_mode|loc_language|developer|developer_script", "|");
    foreach(dvar in whitelist)
    {
        if(isdefined(level.B2EE_RESTRICTED_DVARS[dvar]))
        {
            self observe_cvar(dvar);
            self thread client_dvar_initial_response(dvar);
        }
    }
    self thread b2_cvar_watcher();
}

client_dvar_initial_response(dvar)
{
    value = self await_cvar(dvar);
    if(isdefined(value)) report_dvar_violation(self.name, dvar, value);
}

client_dvar_changed(dvar, new_value, old_value, is_registered, is_latched)
{
    report_dvar_violation(self.name, dvar, new_value);
}

// Judge the value the dvar ends up with, a restart can send a notify that never sticks
host_dvar_changed(dvar, new_value, old_value, is_registered, is_latched)
{
    waittillframeend;
    report_dvar_violation(level.B2EE_HOST_NAME, dvar, getdvar(dvar));
}

report_dvar_violation(source_name, dvar, new)
{
    dvar = tolower(dvar);
    data = level.B2EE_RESTRICTED_DVARS[dvar];
    if(!isdefined(data))
        return;

    if(data.type == "value")
    {
        value = float(new);
        if(value == data.value)
            return;
    }
    else if(data.type == "range")
    {
        value = float(new);
        if(value >= data.min && value <= data.max)
            return;
    }
    else if(data.type == "string")
    {
        if(new == data.value)
            return;
        value = toupper(new);
    }

    //Core dvar violation watermark one per player and dvar
    key = source_name + " " + dvar;
    if(isdefined(level.B2EE_DVAR_WATERMARKS[key])) return;
    level.B2EE_DVAR_WATERMARKS[key] = true;
    text = "DVAR CHANGED:\n" + toupper(dvar) + " " + value;
    if(source_name != level.B2EE_HOST_NAME) text = source_name + "\n" + text;
    generate_watermark(text, (1, 0.6, 0.2), 0.66);
}

add_restricted_dvar_value( dvar_in, value )
{
    dvar = tolower(dvar_in);
    level.B2EE_RESTRICTED_DVARS[dvar] = spawnStruct();
    level.B2EE_RESTRICTED_DVARS[dvar].type = "value";
    level.B2EE_RESTRICTED_DVARS[dvar].value = value;
    setdvar(dvar, value);
    enableDvarChangedNotify(dvar);
}

add_restricted_dvar_range( dvar_in, min, max, normal)
{
    dvar = tolower(dvar_in);
    level.B2EE_RESTRICTED_DVARS[dvar] = spawnStruct();
    level.B2EE_RESTRICTED_DVARS[dvar].type = "range";
    level.B2EE_RESTRICTED_DVARS[dvar].min = min;
    level.B2EE_RESTRICTED_DVARS[dvar].max = max;
    val = getdvarfloat(dvar);
    if(val < min || val > max)
    {
        setdvar(dvar, normal);
    }
    enableDvarChangedNotify(dvar);
}

add_restricted_dvar_string( dvar_in, string )
{
    dvar = tolower(dvar_in);
    level.B2EE_RESTRICTED_DVARS[dvar] = spawnStruct();
    level.B2EE_RESTRICTED_DVARS[dvar].type = "string";
    level.B2EE_RESTRICTED_DVARS[dvar].value = string;
    setdvar(dvar, string);
    enableDvarChangedNotify(dvar);
}

/*
 ************************************************************************************************************
 ******************************************** PERMAPERKS / BANK *********************************************
 ************************************************************************************************************
 Persistent upgrades and a full bank on TranZit, Die Rise and Buried
*/

upgrade_dvars()
{
    if(!is_victis_map()) return;
    upgrades = [];

    foreach(upgrade in level.pers_upgrades)
    {
        foreach(stat_name in upgrade.stat_names)
            upgrades[upgrades.size] = stat_name;
    }

    set_dvar_if_unset("pers_insta_kill", 0);

    foreach(pers_perk in upgrades)
        set_dvar_if_unset(pers_perk, 1);

    //Core permaperks: an upgrade with every stat dvar on is given, any dvar at 0 takes it away
    if(level.B2EE_SUPER_TIMING && !is_tranzit())
    {
        //Super runs keep the upgrades earned on earlier maps, Buried still sets Flopper
        if(is_buried()) force_permaperk("flopper", !upgrade_dvars_on(level.pers_upgrades["flopper"]));
        return;
    }
    keys = getarraykeys(level.pers_upgrades);
    for(i = 0; i < keys.size; i++)
        force_permaperk(keys[i], !upgrade_dvars_on(level.pers_upgrades[keys[i]]));
}

upgrade_dvars_on(upgrade)
{
    foreach(stat_name in upgrade.stat_names)
    {
        if(getdvarint(stat_name) <= 0) return false;
    }
    return true;
}

upgrades_bank()
{
    self.b2_awaiting_permaperks = true;
    if(isdefined(level.pers_upgrades_keys) && level.pers_upgrades_keys.size)
        self b2_check_pers_upgrade(level.pers_upgrades[level.pers_upgrades_keys[0]]);

    //Fridge on Victis maps, only on TranZit during supers
    if(!level.B2EE_SUPER_TIMING || is_tranzit())
        self player_rig_fridge();

    //Core: full bank after the blackscreen
    self thread fill_up_bank();
}

/*
 ************************************************************************************************************
 ************************************************** FRIDGE **************************************************
 ************************************************************************************************************
 Each player's fridge weapon, checked against the fridge list
*/

player_fridge_weapon()
{
    weapon = fridge_default();
    map = level.B2EE_SUPER_TIMING ? "super" : level.script;
    fridge_string = map + "_fridge_" + self.name;
    if(isdefined(level.B2EE_CFG[fridge_string]))
    {
        cfg_weapon = level.B2EE_CFG[fridge_string];
        if(fridge_validation_error(cfg_weapon) == "")
        {
            weapon = cfg_weapon;
        }
    }
    return weapon;
}

player_rig_fridge()
{
    weapon = self player_fridge_weapon();
    //The fridge clears correct locker shared locker
    self maps\mp\zombies\_zm_stats::clear_stored_weapondata("zm_transit");

    wpn = [];
    wpn["clip"] = weaponclipsize(weapon);
    wpn["stock"] = weaponmaxammo(weapon);

    //Weapons not loaded on this map report 0 ammo, use recorded values instead
    if(wpn["clip"] == 0 && wpn["stock"] == 0)
    {
        wpn["clip"] = fridge_recorded_ammo(weapon, "clip");
        wpn["stock"] = fridge_recorded_ammo(weapon, "stock");
    }

    wpn["dw_name"] = weapondualwieldweaponname(weapon);
    wpn["alt_name"] = weaponaltweaponname(weapon);
    wpn["lh_clip"] = ( wpn["dw_name"] != "none" ) ? weaponclipsize(wpn["dw_name"]) : 0;

    if ( wpn["alt_name"] != "none" )
    {
        wpn["alt_clip"] = weaponclipsize(wpn["alt_name"]);
        wpn["alt_stock"] = weaponmaxammo(wpn["alt_name"]);
    }
    else
    {
        wpn["alt_clip"] = 0;
        wpn["alt_stock"] = 0;
    }

    self setdstat("PlayerStatsByMap", "zm_transit", "weaponLocker", "name", weapon);
    self setdstat("PlayerStatsByMap", "zm_transit", "weaponLocker", "clip", wpn["clip"]);
    self setdstat("PlayerStatsByMap", "zm_transit", "weaponLocker", "stock", wpn["stock"]);
    self setdstat("PlayerStatsByMap", "zm_transit", "weaponLocker", "alt_clip", wpn["alt_clip"]);
    self setdstat("PlayerStatsByMap", "zm_transit", "weaponLocker", "alt_stock", wpn["alt_stock"]);
    self setdstat("PlayerStatsByMap", "zm_transit", "weaponLocker", "lh_clip", wpn["lh_clip"]);
}

//Hardcoded ammo values for Die Rise/Buried fridge weapons TranZit does not load
fridge_recorded_ammo(weapon, type)
{
    parts = strtok(weapon, "+");
    switch(parts[0])
    {
        case "svu_zm":              clip = 12;  stock = 96;  break;
        case "svu_upgraded_zm":     clip = 12;  stock = 192; break;
        case "pdw57_zm":            clip = 50;  stock = 200; break;
        case "pdw57_upgraded_zm":   clip = 50;  stock = 350; break;
        case "an94_zm":             clip = 30;  stock = 300; break;
        case "an94_upgraded_zm":    clip = 50;  stock = 600; break;
        case "lsat_zm":             clip = 100; stock = 400; break;
        case "lsat_upgraded_zm":    clip = 100; stock = 600; break;
        case "rnma_zm":             clip = 6;   stock = 84;  break;
        case "rnma_upgraded_zm":    clip = 12;  stock = 96;  break;
        default:                    clip = 0;   stock = 0;   break;
    }

    if(type == "clip") return clip;
    return stock;
}

fridge_default()
{
    if(level.B2EE_SUPER_TIMING) return "svu_zm";
    if(is_tranzit()) return "usrpg_upgraded_zm";
    if(is_die_rise()) return "svu_zm";
    if(is_buried())
    {
        if(IS_SOLO) return "tar21_upgraded_zm+mms";
        return "mp5k_zm";
    }
    return "none";
}

fridge_validation_error(weapon)
{
    if(!is_victis_map()) return "Fridge available on TranZit, Die Rise and Buried";

    weapons = [];

    no_attachments = array(
        "judge_zm", "kard_zm", "fiveseven_zm", "beretta93r_zm",
        "fivesevendw_zm", "fivesevendw_upgraded_zm",
        "ak74u_zm", "mp5k_zm", "mp5k_upgraded_zm",
        "870mcs_zm", "rottweil72_zm", "rottweil72_upgraded_zm",
        "saiga12_zm", "srm1216_zm", "m14_zm", "m14_upgraded_zm",
        "saritch_zm", "m16_zm", "m16_gl_upgraded_zm",
        "tar21_zm", "galil_zm", "fnfal_zm", "dsr50_zm",
        "barretm82_zm", "hamr_zm", "usrpg_zm", "usrpg_upgraded_zm",
        "m32_zm", "m32_upgraded_zm", "python_zm", "python_upgraded_zm",
        "qcw05_zm", "xm8_zm", "type95_zm", "rpd_zm", "rpd_upgraded_zm",
        "pdw57_zm", "svu_zm", "an94_zm", "rnma_zm", "rnma_upgraded_zm",
        "lsat_zm"
    );

    foreach(name in no_attachments)
        weapons[name] = [];

    weapons["judge_upgraded_zm"] = array("extbarrel", "dualclip_judge");
    weapons["kard_upgraded_zm"] = array("extbarrel", "dualclip");
    weapons["fiveseven_upgraded_zm"] = array("extbarrel", "dualclip");
    weapons["beretta93r_upgraded_zm"] = array("extbarrel", "dualclip");
    weapons["ak74u_upgraded_zm"] = array("reflex");
    weapons["870mcs_upgraded_zm"] = array("reflex", "extbarrel");
    weapons["saiga12_upgraded_zm"] = array("reflex", "extbarrel");
    weapons["srm1216_upgraded_zm"] = array("reflex", "extbarrel");
    weapons["saritch_upgraded_zm"] = array("dualoptic", "reflex", "rangefinder", "mms");
    weapons["tar21_upgraded_zm"] = array("reflex", "longbreath", "rangefinder", "gl", "mms");
    weapons["galil_upgraded_zm"] = array("reflex");
    weapons["fnfal_upgraded_zm"] = array("reflex");
    weapons["dsr50_upgraded_zm"] = array("vzoom", "is", "silencer");
    weapons["barretm82_upgraded_zm"] = array("vzoom");
    weapons["hamr_upgraded_zm"] = array("reflex", "grip", "acog");
    weapons["qcw05_upgraded_zm"] = array("reflex", "grip", "dualclip", "sf");
    weapons["xm8_upgraded_zm"] = array("reflex", "longbreath", "rangefinder", "gl", "mms");
    weapons["type95_upgraded_zm"] = array("reflex", "longbreath", "rangefinder", "gl", "mms");
    weapons["pdw57_upgraded_zm"] = array("reflex", "rangefinder", "mms");
    weapons["svu_upgraded_zm"] = array("vzoom");
    weapons["an94_upgraded_zm"] = array("reflex", "grip", "rangefinder", "mms");
    weapons["lsat_upgraded_zm"] = array("rangefinder", "reflex", "grip", "acog");

    has_attachment = issubstr( weapon, "+" );
    parts = strtok(weapon, "+");
    gun_name = parts[0];
    
    if(!isdefined(weapons[gun_name])) return "Not a valid weapon.";
    if(parts.size > 2) return "Multiple attachments not valid.";
    
    if(has_attachment)
    {
        if(!isdefined(parts[1]))
        {
            return "Not a valid attachment.";
        }

        if(weapons[gun_name].size == 0) 
        {
            return "Weapon cannot use attachments."; 
        }

        attachment = parts[1];
        legal_attachment = 0;
        foreach(att in weapons[gun_name])
        {
            if(att == attachment)
            legal_attachment = 1;
        }
        if(!legal_attachment)
        {
            return "Not a valid attachment.";
        }
    }
    else
    {
        if(weapons[gun_name].size > 0) 
        {
            return "Weapon requires an attachment."; 
        }
    }
    
    // Empty error means success. The chat command displays confirmation after saving.
    return "";
}

/*
 ************************************************************************************************************
 ********************************************* EE REPLACEMENTS **********************************************
 ************************************************************************************************************
 Madeup scripts: vanilla Easter egg functions replaced so fewer players can finish them, and Super mode changes
*/

madeup_replaces()
{
    switch ( level.script )
    {
        case "zm_transit": //tranzit
            replacefunc(getfunction("maps/mp/zm_transit_sq", "maxis_sidequest_b"), ::replace_maxis_sidequest_b);
            replacefunc(getfunction("maps/mp/zm_transit_sq", "get_how_many_progressed_from"), ::replace_get_how_many_progressed_from);
            break;

        case "zm_highrise": //die rise
            replacefunc(getfunction("maps/mp/zm_highrise_sq_atd", "sq_atd_elevators"), ::replace_sq_atd_elevators);
            replacefunc(getfunction("maps/mp/zm_highrise_sq_atd", "sq_atd_drg_puzzle"), ::replace_sq_atd_drg_puzzle);
            replacefunc(getfunction("maps/mp/zm_highrise_sq_pts", "wait_for_all_springpads_placed"), ::replace_wait_for_all_springpads_placed);
            replacefunc(getfunction("maps/mp/zm_highrise_sq_pts", "pts_should_player_create_trigs"), ::replace_pts_should_player_create_trigs);
            replacefunc(getfunction("maps/mp/zm_highrise_sq_pts", "pts_should_springpad_create_trigs"), ::replace_pts_should_springpad_create_trigs);
            replacefunc(getfunction("maps/mp/zm_highrise_sq_pts", "pts_putdown_trigs_create_for_spot"), ::replace_pts_putdown_trigs_create_for_spot);
            replacefunc(getfunction("maps/mp/zm_highrise_sq_pts", "place_ball_think"), ::replace_place_ball_think);
            break;

        case "zm_buried": //buried
            replacefunc(getfunction("maps/mp/zm_buried_sq", "sq_metagame"), ::replace_sq_metagame);
            replaceFunc(getfunction("maps/mp/zm_buried_sq_ctw", "ctw_max_wisp_enery_watch"), ::replace_ctw_max_wisp_enery_watch );
            replacefunc(getfunction("maps/mp/zm_buried_sq_tpo", "_are_all_players_in_time_bomb_volume"), ::replace_are_all_players_in_time_bomb_volume);
            replacefunc(getfunction("maps/mp/zm_buried_sq_ip", "sq_bp_set_current_bulb"), ::replace_sq_bp_set_current_bulb);
            replacefunc(getfunction("maps/mp/zm_buried_sq_ows", "ows_target_delete_timer"), ::replace_ows_target_delete_timer);
            replacefunc(getfunction("maps/mp/zm_buried_sq_ows", "ows_targets_start"), ::replace_ows_targets_start);
            break;
    }

    flag_wait("initial_players_connected");
    if ( is_victis_map() ) navcard_set();
    level.starting_player_count = level.players.size;
}

super_replaces()
{
    flag_wait("initial_players_connected");
    if(IS_SOLO && is_tranzit())
        replacefunc(getfunction("maps/mp/zm_transit_sq", "richtofen_sidequest_c"), ::replace_richtofen_sidequest_c);
}

/* ============================================== NAV CARDS =============================================== */

navcard_set()
{
    map = getsubstr(level.script, 3);
    stat_strings = array("sq_" + map + "_started", "navcard_applied_zm_" + map);

    // Build NAV enter cards
    foreach( runner in get_players())
    {
        foreach(stat in stat_strings)
        {
            if(!(runner maps\mp\zombies\_zm_stats::get_global_stat( stat ) ))
            {
                runner maps\mp\gametypes_zm\_globallogic_score::initPersStat( stat, 0 );
                runner maps\mp\zombies\_zm_stats::increment_client_stat( stat, 0 );
            }
        }
    }
}

/* ============================================ EE SIDE RESET ============================================= */

// Unblock both sides on this map, other maps stay for Mined Games
ee_side_reset()
{
    flag_wait("initial_players_connected");
    stat = "sq_" + getsubstr(level.script, 3) + "_last_completed";
    foreach(player in get_players())
        player maps\mp\zombies\_zm_stats::set_global_stat(stat, 0);
}

/* The madeup overrides below are an independent implementation that emulates the behavior of the scripts at
   https://github.com/Hadi77KSA/Plutonium-T6-Any-Player-EE-Scripts */

/* =============================================== TRANZIT ================================================ */

//[Maxis] Allow solo player to complete turbine step
replace_maxis_sidequest_b()
{
    level endon( "power_on" );

    while ( true )
    {
        level waittill( "stun_avogadro", avogadro );

        //MODIFIED: solo needs one powered turbine, not two.
        //Vanilla: if ( isdefined( level.sq_progress["maxis"]["A_turbine_1"] ) && is_true( level.sq_progress["maxis"]["A_turbine_1"].powered ) && ( isdefined( level.sq_progress["maxis"]["A_turbine_2"] ) && is_true( level.sq_progress["maxis"]["A_turbine_2"].powered ) ) )
        if ( isdefined( level.sq_progress["maxis"]["A_turbine_1"] ) && is_true( level.sq_progress["maxis"]["A_turbine_1"].powered ) && ( IS_SOLO || ( isdefined( level.sq_progress["maxis"]["A_turbine_2"] ) && is_true( level.sq_progress["maxis"]["A_turbine_2"].powered ))) )
        //MODIFIED END
        {
            if ( isdefined( avogadro ) && avogadro istouching( level.sq_volume ) )
            {
                level notify( "end_avogadro_turbines" );
                break;
            }
        }
    }

    level notify( "maxis_stage_b" );
    level thread [[getfunction("maps/mp/zm_transit_sq", "maxissay")]]("vox_maxi_avogadro_emp_0", ( 7737, -416, -142 ));
    [[getfunction("maps/mp/zm_transit_sq", "update_sidequest_stats")]]("sq_transit_maxis_stage_3");
    player = get_players();
    player[0] setclientfield( "sq_tower_sparks", 1 );
    player[0] setclientfield( "screecher_maxis_lights", 1 );
    level thread [[getfunction("maps/mp/zm_transit_sq", "maxis_sidequest_complete_check")]]( "B_complete" );
}

//[Maxis] Allow solo player to progress
replace_get_how_many_progressed_from( story, a, b )
{
    //MODIFIED: solo counts one turbine as both.
    //Vanilla: if ( isdefined( level.sq_progress[story][a] ) && !isdefined( level.sq_progress[story][b] ) || !isdefined( level.sq_progress[story][a] ) && isdefined( level.sq_progress[story][b] ) )
    //Vanilla: else if ( isdefined( level.sq_progress[story][a] ) && isdefined( level.sq_progress[story][b] ) )
    if ( !IS_SOLO && (isdefined( level.sq_progress[story][a] ) && !isdefined( level.sq_progress[story][b] ) || !isdefined( level.sq_progress[story][a] ) && isdefined( level.sq_progress[story][b] )) )
        return 1;
    else if ( isdefined( level.sq_progress[story][a] ) && ( IS_SOLO || isdefined( level.sq_progress[story][b] ) ) )
        return 2;
    //MODIFIED END

    return 0;
}

//Lamp posts the Super EMP step needs, read at each lamp so the 2emp command applies at once
super_emp_lights()
{
    if(int(level.B2EE_CFG["super_2emp"])) return SUPER_EMP_LIGHTS;
    return VANILLA_EMP_LIGHTS;
}

//[Richtofen] Super mode: EMP step completes after SUPER_EMP_LIGHTS lamp posts instead of 4 (2emp on), else vanilla
replace_richtofen_sidequest_c()
{
    level endon( "power_off" );
    level endon( "richtofen_sq_complete" );
    screech_zones = getstructarray( "screecher_escape", "targetname" );
    level thread [[getfunction("maps/mp/zm_transit_sq", "screecher_light_hint")]]();
    level thread [[getfunction("maps/mp/zm_transit_sq", "screecher_light_on_sq")]]();
    level.sq_richtofen_c_screecher_lights = [];

    while ( true )
    {
        level waittill( "safety_light_power_off", screecher_zone );

        if ( !level.sq_progress["rich"]["A_complete"] || !level.sq_progress["rich"]["B_complete"] )
        {
            level thread [[getfunction("maps/mp/zm_transit_sq", "richtofensay")]]( "vox_zmba_sidequest_emp_nomag_0" );
            continue;
        }

        level.sq_richtofen_c_screecher_lights[level.sq_richtofen_c_screecher_lights.size] = screecher_zone;
        level.sq_progress["rich"]["C_screecher_light"]++;

        //MODIFIED: super_emp_lights() lamps (2 with 2emp on), not 4.
        //Vanilla: if ( level.sq_progress["rich"]["C_screecher_light"] >= 4 )
        if ( level.sq_progress["rich"]["C_screecher_light"] >= super_emp_lights() )
            break;
        //MODIFIED END

        //MODIFIED: the Super copy of the failure check.
        //Vanilla: level thread check_for_richtofen_c_failure()
        if ( !( isdefined( level.checking_for_richtofen_c_failure ) && level.checking_for_richtofen_c_failure ) )
            level thread super_check_for_richtofen_c_failure();
        //MODIFIED END
    }

    level thread [[getfunction("maps/mp/zm_transit_sq", "richtofensay")]]( "vox_zmba_sidequest_4emp_mag_0" );
    level notify( "richtofen_c_complete" );
    player = get_players();
    player[0] setclientfield( "screecher_sq_lights", 0 );
    level thread [[getfunction("maps/mp/zm_transit_sq", "richtofen_sidequest_complete_check")]]( "C_complete" );
}

//[Richtofen] Super mode: keeps the vanilla 5 s window for the 2 lamps, resets the count if the second lamp is not hit in time
super_check_for_richtofen_c_failure()
{
    if ( !( isdefined( level.checking_for_richtofen_c_failure ) && level.checking_for_richtofen_c_failure ) )
    {
        level.checking_for_richtofen_c_failure = 1;
        wait 5;

        //MODIFIED: super_emp_lights() lamps (2 with 2emp on), not 4.
        //Vanilla: if ( level.sq_progress["rich"]["C_screecher_light"] < 4 )
        if ( level.sq_progress["rich"]["C_screecher_light"] < super_emp_lights() )
        //MODIFIED END
        {
            level thread [[getfunction("maps/mp/zm_transit_sq", "richtofensay")]]( "vox_zmba_sidequest_3emp_mag_0" );
            level.sq_progress["rich"]["C_screecher_light"] = 0;
        }

        level.checking_for_richtofen_c_failure = 0;
    }
}

/* =============================================== DIE RISE =============================================== */

//Require as many elevator symbols as there are players ingame
replace_sq_atd_elevators()
{
    a_elevators = array( "elevator_bldg1b_trigger", "elevator_bldg1d_trigger", "elevator_bldg3b_trigger", "elevator_bldg3c_trigger" );
    a_elevator_flags = array( "sq_atd_elevator0", "sq_atd_elevator1", "sq_atd_elevator2", "sq_atd_elevator3" );

    for ( i = 0; i < a_elevators.size; i++ )
    {
        trig_elevator = getent( a_elevators[i], "targetname" );
        trig_elevator thread [[getfunction("maps/mp/zm_highrise_sq_atd", "sq_atd_watch_elevator")]]( a_elevator_flags[i] );
    }

    //MODIFIED: one elevator per player, not all four.
    //Vanilla: while ( !flag( "sq_atd_elevator0" ) || !flag( "sq_atd_elevator1" ) || !flag( "sq_atd_elevator2" ) || !flag( "sq_atd_elevator3" ) )
    while ( int( flag( "sq_atd_elevator0" ) ) + int( flag( "sq_atd_elevator1" ) ) + int( flag( "sq_atd_elevator2" ) ) + int( flag( "sq_atd_elevator3" ) ) < level.starting_player_count )
    //MODIFIED END
    {
        flag_wait_any_array( a_elevator_flags );
        wait 0.5;
    }

    a_dragon_icons = getentarray( "elevator_dragon_icon", "targetname" );

    foreach ( m_icon in a_dragon_icons )
    {
        v_off_pos = m_icon.m_lit_icon.origin;
        m_icon.m_lit_icon unlink();
        m_icon unlink();
        m_icon.m_lit_icon.origin = m_icon.origin;
        m_icon.origin = v_off_pos;
        m_icon.m_lit_icon linkto( m_icon.m_elevator );
        m_icon linkto( m_icon.m_elevator );
        m_icon playsound( "zmb_sq_symbol_light" );
    }

    flag_set( "sq_atd_elevator_activated" );
    [[getfunction("maps/mp/zm_highrise_sq_atd", "vo_richtofen_atd_elevators")]]();
    level thread [[getfunction("maps/mp/zm_highrise_sq_atd", "vo_maxis_atd_elevators")]]();
}

//Require as many floor symbols as there are players ingame
replace_sq_atd_drg_puzzle()
{
    level.sq_atd_cur_drg = 0;
    a_puzzle_trigs = getentarray( "trig_atd_drg_puzzle", "targetname" );
    a_puzzle_trigs = array_randomize( a_puzzle_trigs );

    for ( i = 0; i < a_puzzle_trigs.size; i++ )
        a_puzzle_trigs[i] thread [[getfunction("maps/mp/zm_highrise_sq_atd", "drg_puzzle_trig_think")]]( i );

    //MODIFIED: one floor symbol per player, not four.
    //Vanilla: while ( level.sq_atd_cur_drg < 4 )
    while ( level.sq_atd_cur_drg < level.starting_player_count )
        wait 1;
    //MODIFIED END

    flag_set( "sq_atd_drg_puzzle_complete" );
    //MODIFIED: the symbols nobody stood on are turned off and shown lit.
    foreach ( t_trig in a_puzzle_trigs )
    {
        if(t_trig.drg_active == 0)
        {
            t_trig disable_trigger();
            symbol = getent( t_trig.target, "targetname" );
            lit_icon = symbol.lit_icon;
            original_pos = symbol.origin;
            symbol.origin = lit_icon.origin;
            lit_icon.origin = original_pos;
        }
    }

    //MODIFIED END
    level thread [[getfunction("maps/mp/zm_highrise_sq_atd", "vo_maxis_atd_order_complete")]]();
}

//[Richtofen] Require only one tramplesteam per player
replace_wait_for_all_springpads_placed( str_type, str_flag )
{
    a_spots = getstructarray( str_type, "targetname" );

    while ( !flag( str_flag ) )
    {
        is_clear = 0;
        foreach ( s_spot in a_spots )
        {
            //MODIFIED: one springpad per player, the other spots may stay empty.
            if ( !isdefined( s_spot.springpad ) ) is_clear++;
        }

        if ( is_clear <= 4 - level.starting_player_count ) flag_set( str_flag );
            //MODIFIED END
        wait 1;
    }
}

//[Maxis] Allow springpad step to complete with <4 players
replace_place_ball_think( t_place_ball, s_lion_spot )
{
    t_place_ball endon( "delete" );
    t_place_ball waittill( "trigger" );

    //MODIFIED: under 4 players the putdown triggers stay.
    if ( level.starting_player_count > 3 )
    {
        [[getfunction("maps/mp/zm_highrise_sq_pts", "pts_putdown_trigs_remove_for_spot")]]( s_lion_spot );
        [[getfunction("maps/mp/zm_highrise_sq_pts", "pts_putdown_trigs_remove_for_spot")]]( s_lion_spot.springpad_buddy );
    }
    //MODIFIED END

    self.zm_sq_has_ball = undefined;
    s_lion_spot.which_ball = self.which_ball;
    self notify( "zm_sq_ball_used" );
    s_lion_spot.zm_pts_animating = 1;
    s_lion_spot.springpad_buddy.zm_pts_animating = 1;
    flag_set( "pts_2_generator_" + level.current_generator + "_started" );
    s_lion_spot.which_generator = level.current_generator;
    level.current_generator++;
    //MODIFIED: a springpad without a buddy flings to itself.
    if ( !isdefined( s_lion_spot.springpad_buddy.springpad ) ) s_lion_spot.springpad_buddy.springpad = s_lion_spot.springpad;
    //MODIFIED END
    s_lion_spot.springpad thread[[getfunction("maps/mp/zm_highrise_sq_pts", "pts_springpad_fling")]]( s_lion_spot.script_noteworthy, s_lion_spot.springpad_buddy.springpad );
    self.t_putdown_ball delete();

    //MODIFIED: 3 players: after the first fling, the ball carrier may place on the opposite trajectory.
    if ( level.starting_player_count == 3 )
    {
        for ( i = 0; i < level.players.size; i++ )
        {
            if ( isdefined( level.players[i].zm_sq_has_ball ) && level.players[i].zm_sq_has_ball )
            {
                foreach ( s_spot in getstructarray( "pts_lion", "targetname" ) )
                {
                    if ( isdefined( s_spot.springpad ) && s_spot != s_lion_spot && s_spot.springpad_buddy != s_lion_spot )
                        replace_pts_putdown_trigs_create_for_spot( s_spot, level.players[i] );
                }
            }
        }
    }
    //MODIFIED END
}

//[Maxis] Solo/3p: ball can be placed on an active tramplesteam without needing a tramplesteam on opposite spot. In 3p only if a ball is already flying.
replace_pts_should_player_create_trigs( player )
{
    a_lion_spots = getstructarray( "pts_lion", "targetname" );

    foreach ( s_lion_spot in a_lion_spots )
    {
        //MODIFIED: solo, or 3 players once a ball flies: no springpad needed on the opposite spot.
        if ( isdefined( s_lion_spot.springpad ) && ( isdefined( s_lion_spot.springpad_buddy.springpad ) || ( ( level.starting_player_count == 1 || ( level.starting_player_count == 3 && flag( "pts_2_generator_1_started" ) ) ) ) ) )
            replace_pts_putdown_trigs_create_for_spot( s_lion_spot, player );
        //MODIFIED END
    }
}

//[Maxis] Solo/3p: allow ball placement on tramplesteam without a receiving spot having a tramplesteam
replace_pts_should_springpad_create_trigs( s_lion_spot )
{
    //MODIFIED: solo, or 3 players once a ball flies: no springpad needed on the opposite spot.
    //Vanilla: if ( isdefined( s_lion_spot.springpad ) && isdefined( s_lion_spot.springpad_buddy.springpad ) )
    if ( isdefined( s_lion_spot.springpad ) && isdefined( s_lion_spot.springpad_buddy ) && ( isdefined( s_lion_spot.springpad_buddy.springpad ) || ( level.starting_player_count == 1 || ( level.starting_player_count == 3 && flag( "pts_2_generator_1_started" ) ) ) ) )
    //MODIFIED END
    {
        a_players = getplayers();

        foreach ( player in a_players )
        {
            if ( isdefined( player.zm_sq_has_ball ) && player.zm_sq_has_ball )
            {
                //MODIFIED: the buddy spot gets a trigger only if it has a springpad.
                replace_pts_putdown_trigs_create_for_spot( s_lion_spot, player );

                if ( isdefined( s_lion_spot.springpad_buddy.springpad ) )
                    replace_pts_putdown_trigs_create_for_spot( s_lion_spot.springpad_buddy, player );
                //MODIFIED END
            }
        }
    }
}

//[Maxis] Picking up a ball lets you place a second ball on a tramplesteam set already flinging one
replace_pts_putdown_trigs_create_for_spot( s_lion_spot, player )
{
    //MODIFIED: the ball check applies only with 4 players.
    //Vanilla: if ( isdefined( s_lion_spot.which_ball ) || isdefined( s_lion_spot.springpad_buddy ) && isdefined( s_lion_spot.springpad_buddy.which_ball ) )
    if ( level.starting_player_count >= 4  && ( isdefined( s_lion_spot.which_ball ) || isdefined( s_lion_spot.springpad_buddy ) && isdefined( s_lion_spot.springpad_buddy.which_ball ) ) )
        return;
    //MODIFIED END

    t_place_ball = [[getfunction("maps/mp/zm_highrise_sq_pts", "sq_pts_create_use_trigger")]]( s_lion_spot.origin, 16, 70, &"ZM_HIGHRISE_SQ_PUTDOWN_BALL" );
    player clientclaimtrigger( t_place_ball );
    t_place_ball.owner = player;
    player thread[[getfunction("maps/mp/zm_highrise_sq_pts", "place_ball_think")]]( t_place_ball, s_lion_spot );

    if ( !isdefined( s_lion_spot.pts_putdown_trigs ) )
        s_lion_spot.pts_putdown_trigs = [];

    s_lion_spot.pts_putdown_trigs[player.characterindex] = t_place_ball;
    level thread[[getfunction("maps/mp/zm_highrise_sq_pts", "pts_putdown_trigs_springpad_delete_watcher")]]( player, s_lion_spot );
}

/* ================================================ BURIED ================================================ */

replace_are_all_players_in_time_bomb_volume( e_volume )
{
    //MODIFIED: every player in the game, not 4.
    n_players_in_position = 0;
    a_players = get_players();
    foreach ( player in a_players )
    {
        if ( player istouching( e_volume ) ) n_players_in_position++;
    }

    return n_players_in_position == a_players.size;
    //MODIFIED END
}

replace_sq_bp_set_current_bulb( str_tag )
{
    level endon( "sq_bp_correct_button" );
    level endon( "sq_bp_wrong_button" );
    level endon( "sq_bp_timeout" );

    if ( isdefined( level.m_sq_bp_active_light ) )
        level.str_sq_bp_active_light = "";

    level.m_sq_bp_active_light = [[getfunction("maps/mp/zm_buried_sq_ip", "sq_bp_light_on")]]( str_tag, "yellow" );
    level.str_sq_bp_active_light = str_tag;

    //MODIFIED: no time limit for 1 or 2 players.
    if ( level.starting_player_count > 2 )
    {
        wait 10;
        level notify( "sq_bp_timeout" );
    }
    //MODIFIED END
}

replace_ctw_max_wisp_enery_watch()
{
    self endon( "death" );
    while ( true )
    {
        //MODIFIED: under 3 players the wisp keeps full energy.
        if( level.starting_player_count < 3)
            self.n_sq_energy = self.n_sq_max_energy;
        //MODIFIED END

        if ( self.n_sq_energy <= 0 )
            flag_set( "sq_wisp_failed" );

        wait 1;
    }
}

replace_ows_target_delete_timer()
{
    self endon( "death" );
    wait 4;
    self notify( "ows_target_timeout" );
    //MODIFIED: the step fails once the allowed misses are used up.
    level.misses_remaining--;

    if ( level.misses_remaining < 0 )
        flag_set( "sq_ows_target_missed" );
    //MODIFIED END
}

replace_ows_targets_start()
{
    n_cur_second = 0;
    flag_clear( "sq_ows_target_missed" );
    //MODIFIED: misses allowed for this run of the targets.
    level.misses_remaining = sharpshooter_allowed_misses();
    //MODIFIED END
    level thread[[getfunction("maps/mp/zm_buried_sq_ows", "sndsidequestowsmusic")]]();
    a_sign_spots = getstructarray( "otw_target_spot", "script_noteworthy" );

    while ( n_cur_second < 40 )
    {
        a_spawn_spots = [[getfunction("maps/mp/zm_buried_sq_ows", "ows_targets_get_cur_spots")]]( n_cur_second );

        if ( isdefined( a_spawn_spots ) && a_spawn_spots.size > 0 )
            [[getfunction("maps/mp/zm_buried_sq_ows", "ows_targets_spawn")]](a_spawn_spots);

        wait 1;
        n_cur_second++;
    }

    if ( !flag( "sq_ows_target_missed" ) )
    {
        flag_set( "sq_ows_success" );
        playsoundatposition( "zmb_sq_target_success", ( 0, 0, 0 ) );
    }
    else
        playsoundatposition( "zmb_sq_target_fail", ( 0, 0, 0 ) );

    level notify( "sndEndOWSMusic" );
}

sharpshooter_allowed_misses()
{
    total_targets = 84;
    switch ( level.starting_player_count )
    {
        case 1: return total_targets - 20;  //Candy Shop 20 targets
        case 2: return total_targets - 39;  // + saloon 19 targets
        default: return 0; //All targets
    }
}

//Super EE reward button
replace_sq_metagame()
{
    level endon( "sq_metagame_player_connected" );
    flag_wait( "sq_intro_vo_done" );

    if ( flag( "sq_started" ) )
        level waittill( "buried_sidequest_achieved" );

    level thread[[getfunction("maps/mp/zm_buried_sq", "sq_metagame_turn_off_watcher")]]();
    is_blue_on = 0;
    is_orange_on = 0;
    m_endgame_machine = getstruct( "sq_endgame_machine", "targetname" );
    a_tags = [];
    a_tags[0][0] = "TAG_LIGHT_1";
    a_tags[0][1] = "TAG_LIGHT_2";
    a_tags[0][2] = "TAG_LIGHT_3";
    a_tags[1][0] = "TAG_LIGHT_4";
    a_tags[1][1] = "TAG_LIGHT_5";
    a_tags[1][2] = "TAG_LIGHT_6";
    a_tags[2][0] = "TAG_LIGHT_7";
    a_tags[2][1] = "TAG_LIGHT_8";
    a_tags[2][2] = "TAG_LIGHT_9";
    a_tags[3][0] = "TAG_LIGHT_10";
    a_tags[3][1] = "TAG_LIGHT_11";
    a_tags[3][2] = "TAG_LIGHT_12";
    a_stat = [];
    a_stat[0] = "sq_transit_last_completed";
    a_stat[1] = "sq_highrise_last_completed";
    a_stat[2] = "sq_buried_last_completed";
    a_stat_nav = [];
    a_stat_nav[0] = "navcard_applied_zm_transit";
    a_stat_nav[1] = "navcard_applied_zm_highrise";
    a_stat_nav[2] = "navcard_applied_zm_buried";
    a_stat_nav_held = [];
    a_stat_nav_held[0] = "navcard_applied_zm_transit";
    a_stat_nav_held[1] = "navcard_applied_zm_highrise";
    a_stat_nav_held[2] = "navcard_applied_zm_buried";
    bulb_on = [];
    bulb_on[0] = 0;
    bulb_on[1] = 0;
    bulb_on[2] = 0;
    level.n_metagame_machine_lights_on = 0;
    flag_wait( "start_zombie_round_logic" );
    [[getfunction("maps/mp/zm_buried_sq", "sq_metagame_clear_lights")]]();
    players = get_players();
    player_count = players.size;

    for ( n_player = 0; n_player < player_count; n_player++ )
    {
        for ( n_stat = 0; n_stat < a_stat.size; n_stat++ )
        {
            if ( isdefined( players[n_player] ) )
            {
                n_stat_value = players[n_player] maps\mp\zombies\_zm_stats::get_global_stat( a_stat[n_stat] );
                n_stat_nav_value = players[n_player] maps\mp\zombies\_zm_stats::get_global_stat( a_stat_nav[n_stat] );
            }

            if ( n_stat_value == 1 )
            {
                m_endgame_machine [[getfunction("maps/mp/zm_buried_sq", "sq_metagame_machine_set_light")]]( n_player, n_stat, "sq_bulb_blue" );
                is_blue_on = 1;
            }
            else if ( n_stat_value == 2 )
            {
                m_endgame_machine [[getfunction("maps/mp/zm_buried_sq", "sq_metagame_machine_set_light")]]( n_player, n_stat, "sq_bulb_orange" );
                is_orange_on = 1;
            }

            if ( n_stat_nav_value )
            {
                level setclientfield( "buried_sq_egm_bulb_" + n_stat, 1 );
                bulb_on[n_stat] = 1;
            }
        }
    }

    //MODIFIED: 3 lights per player in the game, not 12.
    //Vanilla: if ( level.n_metagame_machine_lights_on == 12 )
    if ( level.n_metagame_machine_lights_on == player_count * 3 )
    //MODIFIED END
    {
        if ( is_blue_on && is_orange_on )
            return;
        else if ( !bulb_on[0] || !bulb_on[1] || !bulb_on[2] )
            return;
    }
    else
        return;

    m_endgame_machine.activate_trig = spawn( "trigger_radius", m_endgame_machine.origin, 0, 128, 72 );
    m_endgame_machine.activate_trig waittill( "trigger" );
    m_endgame_machine.activate_trig delete();
    m_endgame_machine.activate_trig = undefined;
    level setclientfield( "buried_sq_egm_animate", 1 );
    m_endgame_machine.endgame_trig = spawn( "trigger_radius_use", m_endgame_machine.origin, 0, 16, 16 );
    m_endgame_machine.endgame_trig setcursorhint( "HINT_NOICON" );
    m_endgame_machine.endgame_trig sethintstring( &"ZM_BURIED_SQ_EGM_BUT" );
    m_endgame_machine.endgame_trig triggerignoreteam();
    m_endgame_machine.endgame_trig usetriggerrequirelookat();
    m_endgame_machine.endgame_trig waittill( "trigger" );
    m_endgame_machine.endgame_trig delete();
    m_endgame_machine.endgame_trig = undefined;
    level thread[[getfunction("maps/mp/zm_buried_sq", "sq_metagame_clear_tower_pieces")]]();
    playsoundatposition( "zmb_endgame_mach_button", m_endgame_machine.origin );
    players = get_players();

    foreach ( player in players )
    {
        for ( i = 0; i < a_stat.size; i++ )
        {
            player maps\mp\zombies\_zm_stats::set_global_stat( a_stat[i], 0 );
            player maps\mp\zombies\_zm_stats::set_global_stat( a_stat_nav_held[i], 0 );
            player maps\mp\zombies\_zm_stats::set_global_stat( a_stat_nav[i], 0 );
        }
    }

    [[getfunction("maps/mp/zm_buried_sq", "sq_metagame_clear_lights")]]();

    if ( is_orange_on )
        level notify( "end_game_reward_starts_maxis" );
    else
        level notify( "end_game_reward_starts_richtofen" );
}

/*
 ************************************************************************************************************
 ******************************************* FOV DESPAWN CLAMPING *******************************************
 ************************************************************************************************************
 Zombie despawn and faller checks use the FOV clamped to 65-90, so a high FOV gives no advantage
*/

fov_clamp()
{
    switch ( level.script )
    {
        case "zm_transit":  replacefunc(getfunction("maps/mp/zm_transit_distance_tracking", "player_can_see_me"), ::clamped_player_can_see_me);  break;
        case "zm_highrise": replacefunc(getfunction("maps/mp/zm_highrise_distance_tracking", "player_can_see_me"), ::clamped_player_can_see_me); break;
        case "zm_prison":   replacefunc(getfunction("maps/mp/zm_alcatraz_distance_tracking", "player_can_see_me"), ::clamped_player_can_see_me); break;
        case "zm_buried":   replacefunc(getfunction("maps/mp/zm_buried_distance_tracking", "player_can_see_me"), ::clamped_player_can_see_me);   break;
        case "zm_tomb":     replacefunc(getfunction("maps/mp/zm_tomb_distance_tracking", "player_can_see_me"), ::clamped_player_can_see_me);     break;
    }

    replacefunc(getfunction("maps/mp/zombies/_zm_ai_faller", "in_player_fov"), ::ai_faller_in_player_fov);
}

clamped_player_can_see_me( player )
{
    playerangles = player getplayerangles();
    playerforwardvec = anglestoforward( playerangles );
    playerunitforwardvec = vectornormalize( playerforwardvec );
    banzaipos = self.origin;
    playerpos = player getorigin();
    playertobanzaivec = banzaipos - playerpos;
    playertobanzaiunitvec = vectornormalize( playertobanzaivec );
    forwarddotbanzai = vectordot( playerunitforwardvec, playertobanzaiunitvec );

    if ( forwarddotbanzai >= 1 )
        anglefromcenter = 0;
    else if ( forwarddotbanzai <= -1 )
        anglefromcenter = 180;
    else
        anglefromcenter = acos( forwarddotbanzai );

    //MODIFIED: FOV clamped to 65-90.
    //Vanilla: playerfov = getdvarfloat( #"cg_fov" )
    playerfov = max(65.0, min(90.0, getdvarfloat( #"cg_fov" )));
    //MODIFIED END
    banzaivsplayerfovbuffer = getdvarfloat( #"g_banzai_player_fov_buffer" );

    if ( banzaivsplayerfovbuffer <= 0 )
        banzaivsplayerfovbuffer = 0.2;

    playercanseeme = anglefromcenter <= playerfov * 0.5 * ( 1 - banzaivsplayerfovbuffer );
    return playercanseeme;
}

ai_faller_in_player_fov( player )
{
    playerangles = player getplayerangles();
    playerforwardvec = anglestoforward( playerangles );
    playerunitforwardvec = vectornormalize( playerforwardvec );
    banzaipos = self.origin;
    playerpos = player getorigin();
    playertobanzaivec = banzaipos - playerpos;
    playertobanzaiunitvec = vectornormalize( playertobanzaivec );
    forwarddotbanzai = vectordot( playerunitforwardvec, playertobanzaiunitvec );
    anglefromcenter = acos( forwarddotbanzai );
    //MODIFIED: FOV clamped to 65-90.
    //Vanilla: playerfov = getdvarfloat( #"cg_fov" )
    playerfov = max(65.0, min(90.0, getdvarfloat( #"cg_fov" )));
    //MODIFIED END
    banzaivsplayerfovbuffer = getdvarfloat( #"g_banzai_player_fov_buffer" );

    if ( banzaivsplayerfovbuffer <= 0 )
        banzaivsplayerfovbuffer = 0.2;

    inplayerfov = anglefromcenter <= playerfov * 0.5 * ( 1 - banzaivsplayerfovbuffer );
    return inplayerfov;
}
