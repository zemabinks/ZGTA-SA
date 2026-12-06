// SPDX-License-Identifier: AGPL-3.0-only
#include <a_samp>
new TestVehicle,TestCab;
main() {}
public OnGameModeInit()
{
    AddPlayerClass(7,1510.0,-1720.0,13.5,0.0,0,0,0,0,0,0);
    TestVehicle=AddStaticVehicle(411,1512.0,-1720.0,13.5,0.0,1,2);
    TestCab=AddStaticVehicle(525,1512.0,-1726.0,13.5,0.0,1,2);
    print("ZGTA_UNOCCUPIED_READY");
    return 1;
}
public OnPlayerCommandText(playerid,cmdtext[])
{
    if (!strcmp(cmdtext,"/tow",true))
    {
        RemovePlayerFromVehicle(playerid);
        AttachTrailerToVehicle(TestVehicle,TestCab);
        PutPlayerInVehicle(playerid,TestCab,0);
        SendClientMessage(playerid,-1,"UNOCCUPIED_TOW");
        return 1;
    }
    if (!strcmp(cmdtext,"/tow-snapshot",true))
    {
        printf("ZGTA_UNOCCUPIED {\"event\":\"tow\",\"cab\":%d,\"trailer\":%d,\"state\":%d}",
            TestCab,GetVehicleTrailer(TestCab),GetPlayerState(playerid));
        SendClientMessage(playerid,-1,"UNOCCUPIED_TOW_SNAPSHOT");
        return 1;
    }
    if (!strcmp(cmdtext,"/near",true))
    {
        new Float:x,Float:y,Float:z;
        GetVehiclePos(TestVehicle,x,y,z);SetPlayerPos(playerid,x,y,z);
        SendClientMessage(playerid,-1,"UNOCCUPIED_NEAR");
        return 1;
    }
    if (!strcmp(cmdtext,"/far",true))
    {
        SetPlayerPos(playerid,1535.0,-1720.0,13.5);
        SendClientMessage(playerid,-1,"UNOCCUPIED_FAR");
        return 1;
    }
    if (!strcmp(cmdtext,"/deny",true) || !strcmp(cmdtext,"/allow",true))
    {
        new deny=!strcmp(cmdtext,"/deny",true);
        SetPVarInt(playerid,"denyUnoccupied",deny);
        if (deny) SendClientMessage(playerid,-1,"UNOCCUPIED_DENY");
        else SendClientMessage(playerid,-1,"UNOCCUPIED_ALLOW");
        return 1;
    }
    if (!strcmp(cmdtext,"/passenger",true) || !strcmp(cmdtext,"/driver",true))
    {
        PutPlayerInVehicle(playerid,TestVehicle,!strcmp(cmdtext,"/driver",true) ? 0:1);
        return 1;
    }
    if (!strcmp(cmdtext,"/snapshot",true))
    {
        new Float:x,Float:y,Float:z,Float:health;
        GetVehiclePos(TestVehicle,x,y,z);GetVehicleHealth(TestVehicle,health);
        printf("ZGTA_UNOCCUPIED {\"event\":\"snapshot\",\"player\":%d,\"state\":%d,\"seat\":%d,\"x\":%.5f,\"y\":%.5f,\"z\":%.5f,\"health\":%.3f}",
            playerid,GetPlayerState(playerid),GetPlayerVehicleSeat(playerid),x,y,z,health);
        SendClientMessage(playerid,-1,"UNOCCUPIED_SNAPSHOT");
        return 1;
    }
    return 0;
}
public OnUnoccupiedVehicleUpdate(vehicleid,playerid,passenger_seat,Float:new_x,Float:new_y,Float:new_z,Float:vel_x,Float:vel_y,Float:vel_z)
{
    new Float:old_x,Float:old_y,Float:old_z;
    GetVehiclePos(vehicleid,old_x,old_y,old_z);
    printf("ZGTA_UNOCCUPIED {\"event\":\"update\",\"player\":%d,\"vehicle\":%d,\"seat\":%d,\"denied\":%d,\"x\":%.5f,\"y\":%.5f,\"z\":%.5f,\"oldX\":%.5f,\"oldY\":%.5f,\"oldZ\":%.5f,\"vx\":%.5f,\"vy\":%.5f,\"vz\":%.5f}",
        playerid,vehicleid,passenger_seat,GetPVarInt(playerid,"denyUnoccupied"),new_x,new_y,new_z,old_x,old_y,old_z,vel_x,vel_y,vel_z);
    return !GetPVarInt(playerid,"denyUnoccupied");
}
public OnPlayerStateChange(playerid,newstate,oldstate)
{
    printf("ZGTA_UNOCCUPIED {\"event\":\"state\",\"player\":%d,\"state\":%d,\"seat\":%d,\"vehicle\":%d}",
        playerid,newstate,GetPlayerVehicleSeat(playerid),GetPlayerVehicleID(playerid));
    return 1;
}
public OnTrailerUpdate(playerid,vehicleid)
{
    printf("ZGTA_UNOCCUPIED {\"event\":\"trailer\",\"player\":%d,\"vehicle\":%d}",playerid,vehicleid);
    return 1;
}
