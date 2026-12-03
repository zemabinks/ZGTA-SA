// SPDX-License-Identifier: AGPL-3.0-only
#include <open.mp>
new cab, trailer, towtruck, car;
main() {}
public OnGameModeInit() {
    ManualVehicleEngineAndLights();
    AddPlayerClass(7,1510.0,-1720.0,13.5,0.0,WEAPON_FIST,0,WEAPON_FIST,0,WEAPON_FIST,0);
    cab=AddStaticVehicle(403,1512.0,-1720.0,13.5,0.0,1,1);
    trailer=AddStaticVehicle(435,1512.0,-1729.0,13.5,0.0,1,1);
    towtruck=AddStaticVehicle(525,1522.0,-1720.0,13.5,0.0,1,1);
    car=AddStaticVehicle(411,1522.0,-1727.0,13.5,0.0,1,1);
    UpdateVehicleDamageStatus(car,0x03020031,0x03040201,69,5);
    AddStaticVehicleEx(596,1515.0,-1714.0,13.5,0.0,0,1,-1,true);
    return 1;
}
public OnPlayerCommandText(playerid, cmdtext[]) {
    new parent=GetPlayerVehicleID(playerid);
    if(parent!=cab && parent!=towtruck) return 0;
    if(!strcmp(cmdtext,"/params",true)) {
        SetVehicleParamsEx(parent,1,1,0,1,1,1,0);
        SetVehicleParamsCarDoors(parent,1,0,1,0);
        SetVehicleParamsCarWindows(parent,1,0,1,0);
        return 1;
    }
    if(!strcmp(cmdtext,"/paramsreset",true)) {
        SetVehicleParamsEx(parent,1,0,0,0,0,0,0);
        SetVehicleParamsCarDoors(parent,0,0,0,0);
        SetVehicleParamsCarWindows(parent,0,0,0,0);
        return 1;
    }
    if(!strcmp(cmdtext,"/damage",true)) {UpdateVehicleDamageStatus(parent,0x03020031,0x03040201,69,5);return 1;}
    if(!strcmp(cmdtext,"/repair",true)) {UpdateVehicleDamageStatus(parent,0,0,0,0);return 1;}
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

public OnVehicleDamageStatusUpdate(vehicleid, playerid) {
    new VEHICLE_PANEL_STATUS:panels, VEHICLE_DOOR_STATUS:doors, VEHICLE_LIGHT_STATUS:lights, VEHICLE_TYRE_STATUS:tyres;
    GetVehicleDamageStatus(vehicleid,panels,doors,lights,tyres);
    printf("ZGTA_DAMAGE %d %d %d %d %d %d",playerid,vehicleid,panels,doors,lights,tyres);
    return 1;
}
