// SPDX-License-Identifier: AGPL-3.0-only
// Independent isolated server fixture; no original game resources.
#include <a_samp>
new Phase[MAX_PLAYERS][32];
main() {}
public OnGameModeInit()
{
    SetGameModeText("ZGTA combat report QA");
    AddPlayerClass(7, 1510.0, -1720.0, 13.5, 0.0, 22, 500, 25, 50, 0, 0);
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
    if (!strcmp(cmdtext, "/phase ", true, 7))
    {
        strmid(Phase[playerid], cmdtext, 7, strlen(cmdtext), 32);
        return 1;
    }
    return 0;
}
public OnPlayerGiveDamage(playerid, damagedid, Float:amount, weaponid, bodypart)
{
    new name[MAX_PLAYER_NAME + 1];
    GetPlayerName(playerid, name, sizeof name);
    printf("ZGTA_DAMAGE {\"name\":\"%s\",\"phase\":\"%s\",\"target\":%d,\"amount\":%f,\"weapon\":%d,\"selected\":%d,\"body\":%d}",
        name, Phase[playerid], damagedid, amount, weaponid, GetPlayerWeapon(playerid), bodypart);
    return 1;
}
