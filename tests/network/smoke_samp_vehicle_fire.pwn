// SPDX-License-Identifier: AGPL-3.0-only
// Isolated owned-server fixture: connect as NativeFire595, spawn and board normally.
#include <open.mp>
main() {}
new car = INVALID_VEHICLE_ID;
new bool:scheduled[MAX_PLAYERS];
new bool:ignited[MAX_PLAYERS];
forward IgniteTestVehicle(playerid);
public OnGameModeInit() {
    SetGameModeText("ZGTA native fire regression");
    SetWorldTime(23); SetWeather(0); UsePlayerPedAnims();
    AddPlayerClass(7,2044.5,-1614.5,13.4,0.0,WEAPON_FIST,0,WEAPON_FIST,0,WEAPON_FIST,0);
    car=CreateVehicle(411,2041.87,-1612.3,13.1,0.0,1,1,-1);
    printf("ZFIRE_SERVER_READY car=%d",car); return 1;
}
public OnPlayerConnect(playerid) {
    new name[MAX_PLAYER_NAME]; GetPlayerName(playerid,name,sizeof name);
    if (strcmp(name,"NativeFire595")) { Kick(playerid); return 1; }
    scheduled[playerid]=false; ignited[playerid]=false; return 1;
}
public OnPlayerSpawn(playerid) {
    SetPlayerPos(playerid,2044.5,-1614.5,13.4); SetPlayerFacingAngle(playerid,0.0);
    SetCameraBehindPlayer(playerid); print("ZFIRE_PLAYER_SPAWN"); return 1;
}
public OnPlayerStateChange(playerid,PLAYER_STATE:newstate,PLAYER_STATE:oldstate) {
    printf("ZFIRE_STATE player=%d new=%d old=%d",playerid,_:newstate,_:oldstate);
    if (newstate==PLAYER_STATE_DRIVER && GetPlayerVehicleID(playerid)==car && !scheduled[playerid]) {
        scheduled[playerid]=true; SetTimerEx("IgniteTestVehicle",6000,false,"i",playerid);
        print("ZFIRE_SCHEDULED");
    }
    return 1;
}
public IgniteTestVehicle(playerid) {
    if (!IsPlayerConnected(playerid) || GetPlayerState(playerid)!=PLAYER_STATE_DRIVER || GetPlayerVehicleID(playerid)!=car) {
        print("ZFIRE_CANCELLED_NOT_DRIVER"); return 1;
    }
    SetVehicleHealth(car,200.0); ignited[playerid]=true;
    printf("ZFIRE_IGNITED player=%d car=%d hp=200",playerid,car); return 1;
}
