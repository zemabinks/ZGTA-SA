// SPDX-License-Identifier: AGPL-3.0-only
// Independent isolated server fixture; no original game resources.
#include <a_samp>
new Phase[MAX_PLAYERS][32];
new TestVehicle;
new Float:LastVehicleHealth[MAX_PLAYERS];
main() {}
public OnGameModeInit()
{
#if defined ZGTA_TEST_VFF
    EnableVehicleFriendlyFire();
#endif
    SetGameModeText("ZGTA combat report QA");
    AddPlayerClass(7, 1510.0, -1720.0, 13.5, 0.0, 22, 500, 25, 50, 0, 0);
    TestVehicle = AddStaticVehicle(411, 1510.0, -1715.0, 13.5, 0.0, 3, 3);
    print("ZGTA_DAMAGE_READY");
    return 1;
}
public OnPlayerSpawn(playerid)
{
    SetPlayerPos(playerid, 1510.0 + playerid, -1720.0, 13.5);
    SetPlayerHealth(playerid, 100.0);
    SetPlayerArmour(playerid, 0.0);
    Phase[playerid] = "spawn";
    return 1;
}
public OnPlayerCommandText(playerid, cmdtext[])
{
    if (!strcmp(cmdtext, "/vehicle", true))
    {
        Phase[playerid] = "vehicle";
        LastVehicleHealth[playerid] = 0.0;
        PutPlayerInVehicle(playerid, TestVehicle, 0);
        return 1;
    }
    if (!strcmp(cmdtext, "/leave", true))
    {
        RemovePlayerFromVehicle(playerid);
        SetPlayerPos(playerid, 1510.0 + playerid, -1720.0, 13.5);
        Phase[playerid] = "spawn";
        return 1;
    }
    if (!strcmp(cmdtext, "/passenger", true))
    {
        Phase[playerid] = "passenger";
        PutPlayerInVehicle(playerid, TestVehicle, 1);
        return 1;
    }
    if (!strcmp(cmdtext, "/friendly", true) || !strcmp(cmdtext, "/enemy", true))
    {
        new same = !strcmp(cmdtext, "/friendly", true);
        for (new id; id < MAX_PLAYERS; id++) if (IsPlayerConnected(id))
            SetPlayerTeam(id, id == playerid || same ? 17 : 18);
        if (same) Phase[playerid] = "friendly";
        else Phase[playerid] = "enemy";
        return 1;
    }
    if (!strcmp(cmdtext, "/incoming", true))
    {
        Phase[playerid] = "incoming";
        SetPlayerHealth(playerid, 100.0);
        SetPlayerArmour(playerid, 10.0);
        TogglePlayerControllable(playerid, 0);
        return 1;
    }
    if (!strcmp(cmdtext, "/phase ", true, 7))
    {
        strmid(Phase[playerid], cmdtext, 7, strlen(cmdtext), 32);
        return 1;
    }
    return 0;
}
public OnPlayerUpdate(playerid)
{
    if (GetPlayerState(playerid) == PLAYER_STATE_DRIVER && GetPlayerVehicleID(playerid) == TestVehicle)
    {
        new Float:health;
        GetVehicleHealth(TestVehicle, health);
        if (health != LastVehicleHealth[playerid])
        {
            LastVehicleHealth[playerid] = health;
            new name[MAX_PLAYER_NAME + 1];
            GetPlayerName(playerid, name, sizeof name);
            printf("ZGTA_HULL {\"name\":\"%s\",\"vehicle\":%d,\"health\":%f}", name, TestVehicle, health);
        }
    }
    return 1;
}
public OnPlayerTakeDamage(playerid, issuerid, Float:amount, weaponid, bodypart)
{
    new name[MAX_PLAYER_NAME + 1];
    GetPlayerName(playerid, name, sizeof name);
    printf("ZGTA_TAKE {\"name\":\"%s\",\"phase\":\"%s\",\"source\":%d,\"amount\":%f,\"weapon\":%d,\"body\":%d}",
        name, Phase[playerid], issuerid, amount, weaponid, bodypart);
    // The victim's actual native runtime owns injury. Never fake it here.
    return 1;
}
public OnPlayerDeath(playerid, killerid, reason)
{
    new name[MAX_PLAYER_NAME + 1];
    GetPlayerName(playerid, name, sizeof name);
    printf("ZGTA_COMBAT_DEATH {\"name\":\"%s\",\"killer\":%d,\"reason\":%d}", name, killerid, reason);
    return 1;
}
public OnPlayerGiveDamage(playerid, damagedid, Float:amount, weaponid, bodypart)
{
    new name[MAX_PLAYER_NAME + 1];
    GetPlayerName(playerid, name, sizeof name);
    printf("ZGTA_DAMAGE {\"name\":\"%s\",\"phase\":\"%s\",\"target\":%d,\"amount\":%f,\"weapon\":%d,\"selected\":%d,\"body\":%d}",
        name, Phase[playerid], damagedid, amount, weaponid, GetPlayerWeapon(playerid), bodypart);
    return 1;
}
