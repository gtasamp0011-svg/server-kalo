/*
    RP Dev Gamemode - base v0.1

    Fitur:
    - Register / login (SQLite + SHA256 + salt)
    - Simpan data akun: uang, skin, level, admin, posisi, interior, vw
    - Chat lokal (radius 20m), /me, /do, /b
    - Command dasar: /help /stats
    - Admin dasar: /setadmin /kick /goto /setmoney
    - Auto save tiap 5 menit

    Hanya butuh a_samp.inc (bawaan). Tidak perlu plugin.
*/

#include <a_samp>

// ---------------------------------------------------------------
// Konfigurasi
// ---------------------------------------------------------------
#define GM_NAME             "RP Dev v0.1"
#define DB_FILE             "rp.db"

#define MIN_PASS_LEN        5
#define MAX_PASS_LEN        32
#define MAX_LOGIN_TRIES     3
#define CHAT_RANGE          20.0

#define DIALOG_REGISTER     1
#define DIALOG_LOGIN        2

#define COL_WHITE           0xFFFFFFFF
#define COL_RED             0xFF6347FF
#define COL_GREEN           0x33AA33FF
#define COL_YELLOW          0xFFFF00FF
#define COL_GREY            0xAFAFAFFF
#define COL_PURPLE          0xC2A2DAFF
#define COL_INFO            0x00BFFFFF

// Spawn default (balai kota Los Santos) dan spawn setelah mati (rumah sakit)
#define DEF_X               1481.0
#define DEF_Y               -1747.0
#define DEF_Z               13.5
#define HOSP_X              1177.5
#define HOSP_Y              -1323.8
#define HOSP_Z              14.0
#define HOSP_A              270.0

// ---------------------------------------------------------------
// Data pemain
// ---------------------------------------------------------------
enum E_PLAYER
{
    pSqlID,
    pHash[65],
    pSalt[17],
    pMoney,
    pSkin,
    pAdmin,
    pLevel,
    Float:pPosX,
    Float:pPosY,
    Float:pPosZ,
    Float:pPosA,
    pInterior,
    pWorld,
    bool:pLogged,
    bool:pFirstSpawn,
    bool:pAuthShown,
    pTries
}

new pData[MAX_PLAYERS][E_PLAYER];
new DB:gDB;

forward AutoSave();

// ---------------------------------------------------------------
// Utilitas
// ---------------------------------------------------------------
stock ResetPlayerData(playerid)
{
    new empty[E_PLAYER];
    pData[playerid] = empty;
}

stock GetRPName(playerid, dest[], len)
{
    GetPlayerName(playerid, dest, len);
    for (new i = 0; dest[i] != EOS; i++)
    {
        if (dest[i] == '_') dest[i] = ' ';
    }
}

stock IsValidTarget(id)
{
    return (id >= 0 && id < MAX_PLAYERS && IsPlayerConnected(id) && pData[id][pLogged]);
}

stock ProximityMessage(playerid, Float:radius, color, const msg[])
{
    new Float:x, Float:y, Float:z;
    GetPlayerPos(playerid, x, y, z);
    new vw = GetPlayerVirtualWorld(playerid);

    for (new i = 0, m = GetMaxPlayers(); i < m; i++)
    {
        if (!IsPlayerConnected(i) || !pData[i][pLogged]) continue;
        if (GetPlayerVirtualWorld(i) != vw) continue;
        if (IsPlayerInRangeOfPoint(i, radius, x, y, z))
        {
            SendClientMessage(i, color, msg);
        }
    }
}

// Pisahkan "kata_pertama sisa_kalimat"
stock SplitFirst(const src[], first[], flen, rest[], rlen)
{
    new pos = strfind(src, " ");
    if (pos == -1)
    {
        strmid(first, src, 0, strlen(src), flen);
        rest[0] = EOS;
    }
    else
    {
        strmid(first, src, 0, pos, flen);
        new start = pos + 1;
        while (src[start] == ' ') start++;
        strmid(rest, src, start, strlen(src), rlen);
    }
}

// ---------------------------------------------------------------
// Database
// ---------------------------------------------------------------
stock DB_Escape(const src[], dest[], len)
{
    new j = 0;
    for (new i = 0; src[i] != EOS && j < len - 2; i++)
    {
        if (src[i] == '\'') dest[j++] = '\'';
        dest[j++] = src[i];
    }
    dest[j] = EOS;
}

stock DB_Int(DBResult:res, const field[])
{
    new b[32];
    db_get_field_assoc(res, field, b, sizeof b);
    return strval(b);
}

stock Float:DB_Float(DBResult:res, const field[])
{
    new b[32];
    db_get_field_assoc(res, field, b, sizeof b);
    return floatstr(b);
}

stock DB_Init()
{
    gDB = db_open(DB_FILE);
    if (gDB == DB:0)
    {
        print("[RP] ERROR: gagal membuka database!");
        return 0;
    }

    db_free_result(db_query(gDB, "CREATE TABLE IF NOT EXISTS accounts (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE COLLATE NOCASE, password TEXT NOT NULL, salt TEXT NOT NULL, money INTEGER DEFAULT 5000, skin INTEGER DEFAULT 29, admin INTEGER DEFAULT 0, level INTEGER DEFAULT 1, posx REAL DEFAULT 1481.0, posy REAL DEFAULT -1747.0, posz REAL DEFAULT 13.5, posa REAL DEFAULT 0.0, interior INTEGER DEFAULT 0, vw INTEGER DEFAULT 0)"));
    print("[RP] Database siap.");
    return 1;
}

stock bool:LoadAccount(playerid)
{
    new name[MAX_PLAYER_NAME], esc[MAX_PLAYER_NAME * 2], query[128];
    GetPlayerName(playerid, name, sizeof name);
    DB_Escape(name, esc, sizeof esc);
    format(query, sizeof query, "SELECT * FROM accounts WHERE name = '%s' LIMIT 1", esc);

    new DBResult:res = db_query(gDB, query);
    if (res == DBResult:0) return false;

    if (db_num_rows(res) < 1)
    {
        db_free_result(res);
        return false;
    }

    pData[playerid][pSqlID]    = DB_Int(res, "id");
    pData[playerid][pMoney]    = DB_Int(res, "money");
    pData[playerid][pSkin]     = DB_Int(res, "skin");
    pData[playerid][pAdmin]    = DB_Int(res, "admin");
    pData[playerid][pLevel]    = DB_Int(res, "level");
    pData[playerid][pPosX]     = DB_Float(res, "posx");
    pData[playerid][pPosY]     = DB_Float(res, "posy");
    pData[playerid][pPosZ]     = DB_Float(res, "posz");
    pData[playerid][pPosA]     = DB_Float(res, "posa");
    pData[playerid][pInterior] = DB_Int(res, "interior");
    pData[playerid][pWorld]    = DB_Int(res, "vw");
    db_get_field_assoc(res, "password", pData[playerid][pHash], 65);
    db_get_field_assoc(res, "salt", pData[playerid][pSalt], 17);

    db_free_result(res);
    return true;
}

stock SavePlayer(playerid)
{
    if (!pData[playerid][pLogged]) return 0;

    new Float:x, Float:y, Float:z, Float:a, query[400];
    GetPlayerPos(playerid, x, y, z);
    GetPlayerFacingAngle(playerid, a);

    pData[playerid][pMoney]    = GetPlayerMoney(playerid);
    pData[playerid][pSkin]     = GetPlayerSkin(playerid);
    pData[playerid][pInterior] = GetPlayerInterior(playerid);
    pData[playerid][pWorld]    = GetPlayerVirtualWorld(playerid);

    format(query, sizeof query, "UPDATE accounts SET money=%d, skin=%d, admin=%d, level=%d, posx=%.4f, posy=%.4f, posz=%.4f, posa=%.4f, interior=%d, vw=%d WHERE id=%d",
        pData[playerid][pMoney],
        pData[playerid][pSkin],
        pData[playerid][pAdmin],
        pData[playerid][pLevel],
        x, y, z, a,
        pData[playerid][pInterior],
        pData[playerid][pWorld],
        pData[playerid][pSqlID]);

    db_free_result(db_query(gDB, query));
    return 1;
}

// ---------------------------------------------------------------
// Login / Register
// ---------------------------------------------------------------
stock GenSalt(salt[])
{
    for (new i = 0; i < 16; i++) salt[i] = 'a' + random(26);
    salt[16] = EOS;
}

stock ShowRegisterDialog(playerid)
{
    new name[MAX_PLAYER_NAME], msg[256];
    GetPlayerName(playerid, name, sizeof name);
    format(msg, sizeof msg, "{FFFFFF}Selamat datang di {00BFFF}RP Dev{FFFFFF}!\nAkun {FFFF00}%s{FFFFFF} belum terdaftar.\n\nBuat password (%d-%d karakter):", name, MIN_PASS_LEN, MAX_PASS_LEN);
    ShowPlayerDialog(playerid, DIALOG_REGISTER, DIALOG_STYLE_PASSWORD, "Register", msg, "Daftar", "Keluar");
}

stock ShowLoginDialog(playerid)
{
    new name[MAX_PLAYER_NAME], msg[200];
    GetPlayerName(playerid, name, sizeof name);
    format(msg, sizeof msg, "{FFFFFF}Selamat datang kembali, {FFFF00}%s{FFFFFF}!\n\nMasukkan password:", name);
    ShowPlayerDialog(playerid, DIALOG_LOGIN, DIALOG_STYLE_PASSWORD, "Login", msg, "Login", "Keluar");
}

stock ShowAuthDialog(playerid)
{
    new name[MAX_PLAYER_NAME], esc[MAX_PLAYER_NAME * 2], query[128];
    GetPlayerName(playerid, name, sizeof name);
    DB_Escape(name, esc, sizeof esc);
    format(query, sizeof query, "SELECT id FROM accounts WHERE name = '%s' LIMIT 1", esc);

    new DBResult:res = db_query(gDB, query);
    new bool:exists = false;
    if (res != DBResult:0)
    {
        exists = (db_num_rows(res) > 0);
        db_free_result(res);
    }

    if (exists) ShowLoginDialog(playerid);
    else ShowRegisterDialog(playerid);
}

stock FinishLogin(playerid)
{
    pData[playerid][pLogged]     = true;
    pData[playerid][pFirstSpawn] = true;
    pData[playerid][pTries]      = 0;

    ResetPlayerMoney(playerid);
    GivePlayerMoney(playerid, pData[playerid][pMoney]);

    SetSpawnInfo(playerid, NO_TEAM, pData[playerid][pSkin],
        pData[playerid][pPosX], pData[playerid][pPosY], pData[playerid][pPosZ], pData[playerid][pPosA],
        0, 0, 0, 0, 0, 0);

    SendClientMessage(playerid, COL_GREEN, "Login berhasil. Selamat bermain! Ketik /help untuk daftar command.");
    SpawnPlayer(playerid);
}

// ---------------------------------------------------------------
// Callback utama
// ---------------------------------------------------------------
main()
{
    print("[RP] RP Dev gamemode dimuat.");
}

public OnGameModeInit()
{
    SetGameModeText(GM_NAME);
    DB_Init();

    UsePlayerPedAnims();
    EnableStuntBonusForAll(0);
    ShowPlayerMarkers(PLAYER_MARKERS_MODE_OFF);
    ShowNameTags(1);

    AddPlayerClass(29, DEF_X, DEF_Y, DEF_Z, 0.0, 0, 0, 0, 0, 0, 0);

    SetTimer("AutoSave", 300000, true);
    return 1;
}

public OnGameModeExit()
{
    for (new i = 0, m = GetMaxPlayers(); i < m; i++)
    {
        if (IsPlayerConnected(i)) SavePlayer(i);
    }
    if (gDB != DB:0) db_close(gDB);
    return 1;
}

public AutoSave()
{
    for (new i = 0, m = GetMaxPlayers(); i < m; i++)
    {
        if (IsPlayerConnected(i)) SavePlayer(i);
    }
    return 1;
}

public OnPlayerConnect(playerid)
{
    ResetPlayerData(playerid);
    SendClientMessage(playerid, COL_INFO, "Selamat datang di server RP Dev.");
    return 1;
}

public OnPlayerDisconnect(playerid, reason)
{
    SavePlayer(playerid);
    ResetPlayerData(playerid);
    return 1;
}

public OnPlayerRequestClass(playerid, classid)
{
    if (pData[playerid][pLogged])
    {
        SpawnPlayer(playerid);
        return 1;
    }

    SetPlayerCameraPos(playerid, 1534.0, -1700.0, 60.0);
    SetPlayerCameraLookAt(playerid, 1481.0, -1747.0, 20.0);

    if (!pData[playerid][pAuthShown])
    {
        pData[playerid][pAuthShown] = true;
        ShowAuthDialog(playerid);
    }
    return 1;
}

public OnPlayerRequestSpawn(playerid)
{
    if (!pData[playerid][pLogged])
    {
        SendClientMessage(playerid, COL_RED, "Kamu harus login dulu.");
        return 0;
    }
    return 1;
}

public OnPlayerSpawn(playerid)
{
    if (!pData[playerid][pLogged]) return 1;

    if (pData[playerid][pFirstSpawn])
    {
        pData[playerid][pFirstSpawn] = false;
        SetPlayerInterior(playerid, pData[playerid][pInterior]);
        SetPlayerVirtualWorld(playerid, pData[playerid][pWorld]);
    }
    else
    {
        SetPlayerInterior(playerid, 0);
        SetPlayerVirtualWorld(playerid, 0);
    }
    SetCameraBehindPlayer(playerid);
    return 1;
}

public OnPlayerDeath(playerid, killerid, reason)
{
    // Respawn berikutnya di rumah sakit
    SetSpawnInfo(playerid, NO_TEAM, GetPlayerSkin(playerid), HOSP_X, HOSP_Y, HOSP_Z, HOSP_A, 0, 0, 0, 0, 0, 0);
    return 1;
}

public OnDialogResponse(playerid, dialogid, response, listitem, inputtext[])
{
    switch (dialogid)
    {
        case DIALOG_REGISTER:
        {
            if (!response)
            {
                Kick(playerid);
                return 1;
            }

            new len = strlen(inputtext);
            if (len < MIN_PASS_LEN || len > MAX_PASS_LEN)
            {
                SendClientMessage(playerid, COL_RED, "Password harus 5-32 karakter.");
                ShowRegisterDialog(playerid);
                return 1;
            }

            new salt[17], hash[65], name[MAX_PLAYER_NAME], esc[MAX_PLAYER_NAME * 2], query[256];
            GenSalt(salt);
            SHA256_PassHash(inputtext, salt, hash, sizeof hash);

            GetPlayerName(playerid, name, sizeof name);
            DB_Escape(name, esc, sizeof esc);
            format(query, sizeof query, "INSERT INTO accounts (name, password, salt) VALUES ('%s', '%s', '%s')", esc, hash, salt);
            db_free_result(db_query(gDB, query));

            if (!LoadAccount(playerid) || strcmp(pData[playerid][pHash], hash, false) != 0)
            {
                SendClientMessage(playerid, COL_RED, "Gagal membuat akun. Silakan coba masuk lagi.");
                Kick(playerid);
                return 1;
            }

            FinishLogin(playerid);
            return 1;
        }

        case DIALOG_LOGIN:
        {
            if (!response)
            {
                Kick(playerid);
                return 1;
            }

            if (!LoadAccount(playerid))
            {
                SendClientMessage(playerid, COL_RED, "Akun tidak ditemukan.");
                Kick(playerid);
                return 1;
            }

            new hash[65];
            SHA256_PassHash(inputtext, pData[playerid][pSalt], hash, sizeof hash);

            if (strcmp(hash, pData[playerid][pHash], false) == 0)
            {
                FinishLogin(playerid);
            }
            else
            {
                pData[playerid][pTries]++;
                if (pData[playerid][pTries] >= MAX_LOGIN_TRIES)
                {
                    SendClientMessage(playerid, COL_RED, "Password salah 3 kali. Kamu di-kick.");
                    Kick(playerid);
                }
                else
                {
                    new msg[64];
                    format(msg, sizeof msg, "Password salah! (%d/%d)", pData[playerid][pTries], MAX_LOGIN_TRIES);
                    SendClientMessage(playerid, COL_RED, msg);
                    ShowLoginDialog(playerid);
                }
            }
            return 1;
        }
    }
    return 0;
}

// ---------------------------------------------------------------
// Chat lokal
// ---------------------------------------------------------------
public OnPlayerText(playerid, text[])
{
    if (!pData[playerid][pLogged]) return 0;

    new name[MAX_PLAYER_NAME], msg[144];
    GetRPName(playerid, name, sizeof name);
    format(msg, sizeof msg, "%s says: %s", name, text);
    ProximityMessage(playerid, CHAT_RANGE, COL_WHITE, msg);
    return 0;
}

// ---------------------------------------------------------------
// Command
// ---------------------------------------------------------------
public OnPlayerCommandText(playerid, cmdtext[])
{
    if (!pData[playerid][pLogged])
    {
        SendClientMessage(playerid, COL_RED, "Kamu harus login dulu.");
        return 1;
    }

    new cmd[32], params[128];
    SplitFirst(cmdtext, cmd, sizeof cmd, params, sizeof params);

    new name[MAX_PLAYER_NAME], msg[144];

    // ----- Umum -----
    if (!strcmp(cmd, "/help", true))
    {
        SendClientMessage(playerid, COL_INFO, "=== COMMAND ===");
        SendClientMessage(playerid, COL_WHITE, "/stats  /me [aksi]  /do [keadaan]  /b [ooc lokal]");
        if (pData[playerid][pAdmin] >= 1)
            SendClientMessage(playerid, COL_YELLOW, "Admin: /goto [id]  /kick [id]  /setmoney [id] [jumlah]  /setadmin [id] [level]");
        return 1;
    }

    if (!strcmp(cmd, "/stats", true))
    {
        GetRPName(playerid, name, sizeof name);
        format(msg, sizeof msg, "Nama: %s | Level: %d | Uang: $%d | Admin: %d",
            name, pData[playerid][pLevel], GetPlayerMoney(playerid), pData[playerid][pAdmin]);
        SendClientMessage(playerid, COL_INFO, msg);
        return 1;
    }

    if (!strcmp(cmd, "/me", true))
    {
        if (!strlen(params)) { SendClientMessage(playerid, COL_GREY, "Pakai: /me [aksi]"); return 1; }
        GetRPName(playerid, name, sizeof name);
        format(msg, sizeof msg, "* %s %s", name, params);
        ProximityMessage(playerid, CHAT_RANGE, COL_PURPLE, msg);
        return 1;
    }

    if (!strcmp(cmd, "/do", true))
    {
        if (!strlen(params)) { SendClientMessage(playerid, COL_GREY, "Pakai: /do [keadaan]"); return 1; }
        GetRPName(playerid, name, sizeof name);
        format(msg, sizeof msg, "* %s (( %s ))", params, name);
        ProximityMessage(playerid, CHAT_RANGE, COL_PURPLE, msg);
        return 1;
    }

    if (!strcmp(cmd, "/b", true))
    {
        if (!strlen(params)) { SendClientMessage(playerid, COL_GREY, "Pakai: /b [teks ooc]"); return 1; }
        GetPlayerName(playerid, name, sizeof name);
        format(msg, sizeof msg, "(( [%d] %s: %s ))", playerid, name, params);
        ProximityMessage(playerid, CHAT_RANGE, COL_GREY, msg);
        return 1;
    }

    // ----- Admin -----
    if (!strcmp(cmd, "/setadmin", true))
    {
        // Hanya RCON admin atau admin level 5
        if (!IsPlayerAdmin(playerid) && pData[playerid][pAdmin] < 5)
        {
            SendClientMessage(playerid, COL_RED, "Kamu tidak punya izin.");
            return 1;
        }

        new idStr[12], lvlStr[12];
        SplitFirst(params, idStr, sizeof idStr, lvlStr, sizeof lvlStr);
        new target = strval(idStr), lvl = strval(lvlStr);

        if (!strlen(idStr) || !strlen(lvlStr) || lvl < 0 || lvl > 5)
        {
            SendClientMessage(playerid, COL_GREY, "Pakai: /setadmin [id] [level 0-5]");
            return 1;
        }
        if (!IsValidTarget(target))
        {
            SendClientMessage(playerid, COL_RED, "Pemain tidak ditemukan / belum login.");
            return 1;
        }

        pData[target][pAdmin] = lvl;
        SavePlayer(target);

        GetPlayerName(target, name, sizeof name);
        format(msg, sizeof msg, "Admin level %s diubah menjadi %d.", name, lvl);
        SendClientMessage(playerid, COL_GREEN, msg);
        format(msg, sizeof msg, "Admin level kamu sekarang: %d.", lvl);
        SendClientMessage(target, COL_GREEN, msg);
        return 1;
    }

    if (!strcmp(cmd, "/kick", true))
    {
        if (pData[playerid][pAdmin] < 1) { SendClientMessage(playerid, COL_RED, "Kamu tidak punya izin."); return 1; }

        new target = strval(params);
        if (!strlen(params) || !IsValidTarget(target))
        {
            SendClientMessage(playerid, COL_GREY, "Pakai: /kick [id]");
            return 1;
        }

        GetPlayerName(target, name, sizeof name);
        format(msg, sizeof msg, "%s di-kick oleh admin.", name);
        SendClientMessageToAll(COL_RED, msg);
        Kick(target);
        return 1;
    }

    if (!strcmp(cmd, "/goto", true))
    {
        if (pData[playerid][pAdmin] < 1) { SendClientMessage(playerid, COL_RED, "Kamu tidak punya izin."); return 1; }

        new target = strval(params);
        if (!strlen(params) || !IsValidTarget(target))
        {
            SendClientMessage(playerid, COL_GREY, "Pakai: /goto [id]");
            return 1;
        }

        new Float:x, Float:y, Float:z;
        GetPlayerPos(target, x, y, z);
        SetPlayerInterior(playerid, GetPlayerInterior(target));
        SetPlayerVirtualWorld(playerid, GetPlayerVirtualWorld(target));
        SetPlayerPos(playerid, x + 1.0, y, z);
        return 1;
    }

    if (!strcmp(cmd, "/setmoney", true))
    {
        if (pData[playerid][pAdmin] < 3) { SendClientMessage(playerid, COL_RED, "Kamu tidak punya izin."); return 1; }

        new idStr[12], amtStr[16];
        SplitFirst(params, idStr, sizeof idStr, amtStr, sizeof amtStr);
        new target = strval(idStr), amount = strval(amtStr);

        if (!strlen(idStr) || !strlen(amtStr) || !IsValidTarget(target))
        {
            SendClientMessage(playerid, COL_GREY, "Pakai: /setmoney [id] [jumlah]");
            return 1;
        }

        ResetPlayerMoney(target);
        GivePlayerMoney(target, amount);
        SavePlayer(target);
                SendClientMessage(playerid, COL_GREEN, "Uang pemain diubah.");
        return 1;
    }

    return 0; // command tidak dikenal
}
