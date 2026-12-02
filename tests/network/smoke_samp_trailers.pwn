// SPDX-License-Identifier: AGPL-3.0-only
#include <open.mp>
new cab, trailer, towtruck, car;
main() {}
public OnGameModeInit() {
    AddPlayerClass(7,1510.0,-1720.0,13.5,0.0,WEAPON_FIST,0,WEAPON_FIST,0,WEAPON_FIST,0);
    cab=AddStaticVehicle(403,1512.0,-1720.0,13.5,0.0,1,1);
    trailer=AddStaticVehicle(435,1512.0,-1729.0,13.5,0.0,1,1);
    towtruck=AddStaticVehicle(525,1522.0,-1720.0,13.5,0.0,1,1);
    car=AddStaticVehicle(411,1522.0,-1727.0,13.5,0.0,1,1);
    AddStaticVehicleEx(596,1515.0,-1714.0,13.5,0.0,0,1,-1,true);
    return 1;
}
public OnPlayerCommandText(playerid, cmdtext[]) {
    new parent=GetPlayerVehicleID(playerid);
    if(parent!=cab && parent!=towtruck) return 0;
    if(!strcmp(cmdtext,"/attach",true)) {AttachTrailerToVehicle(parent==cab ? trailer : car,parent);return 1;}
    if(!strcmp(cmdtext,"/detach",true)) {DetachTrailerFromVehicle(parent);return 1;}
    return 0;
}
public OnTrailerUpdate(playerid, vehicleid) {
    new Float:x,Float:y,Float:z;
    GetVehiclePos(vehicleid,x,y,z);
    printf("ZGTA_TOW %d %d %f %f %f",playerid,vehicleid,x,y,z);
    return 1;
}
