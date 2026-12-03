// SPDX-License-Identifier: AGPL-3.0-only
#include <open.mp>
new car;
main() {}
public OnGameModeInit() {
    AddPlayerClass(0,1510.0,-1720.0,13.5,0.0,WEAPON_FIST,0,WEAPON_FIST,0,WEAPON_FIST,0);
    car=AddStaticVehicleEx(411,1515.0,-1720.0,13.5,0.0,1,1,-1,false);
    return 1;
}
public OnPlayerSpawn(playerid) {
    SetVehiclePos(car,1515.0,-1720.0,13.5);SetVehicleZAngle(car,0.0);return 1;
}
public OnPlayerCommandText(playerid,cmdtext[]) {
    if(!strcmp(cmdtext,"/pose_velocity")){SetVehicleVelocity(car,0.2,-0.4,0.6);return 1;}
    if(!strcmp(cmdtext,"/pose_spin")){SetVehicleAngularVelocity(car,0.01,-0.02,0.03);return 1;}
    if(!strcmp(cmdtext,"/pose_motion")) {
        new Float:x,Float:y,Float:z,name[MAX_PLAYER_NAME],message[128];
        GetVehicleVelocity(car,x,y,z);GetPlayerName(playerid,name,sizeof(name));
        format(message,sizeof(message),"ZGTA_VELOCITY_READ %s %.4f %.4f %.4f",name,x,y,z);
        SendClientMessage(playerid,-1,message);printf("%s",message);return 1;
    }
    if(!strcmp(cmdtext,"/pose_warp")) {
        SetVehiclePos(car,1515.0,-1710.0,15.0);SetVehicleZAngle(car,90.0);return 1;
    }
    if(!strcmp(cmdtext,"/pose_parked")) {
        SetVehiclePos(car,1518.0,-1705.0,16.0);SetVehicleZAngle(car,180.0);return 1;
    }
    if(!strcmp(cmdtext,"/pose_foot")) {
        new Float:angle,name[MAX_PLAYER_NAME],message[96];
        GetPlayerFacingAngle(playerid,angle);GetPlayerName(playerid,name,sizeof(name));
        format(message,sizeof(message),"ZGTA_POSE_FOOT %s %.4f",name,angle);
        SendClientMessage(playerid,-1,message);printf("%s",message);return 1;
    }
    if(strcmp(cmdtext,"/pose_read"))return 0;
    new Float:x,Float:y,Float:z,Float:angle,name[MAX_PLAYER_NAME],message[160];
    GetVehiclePos(car,x,y,z);GetVehicleZAngle(car,angle);GetPlayerName(playerid,name,sizeof(name));
    format(message,sizeof(message),"ZGTA_POSE_READ %s %.4f %.4f %.4f %.4f",name,x,y,z,angle);
    SendClientMessage(playerid,-1,message);printf("%s",message);return 1;
}
