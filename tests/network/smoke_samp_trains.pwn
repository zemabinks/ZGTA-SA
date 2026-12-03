// SPDX-License-Identifier: AGPL-3.0-only
// Disposable owned-server fixture; contains no original game resources.
#include <open.mp>
new train;
main() {}
public OnGameModeInit() {
    AddPlayerClass(0,1510.0,-1720.0,13.5,0.0,WEAPON_FIST,0,WEAPON_FIST,0,WEAPON_FIST,0);
    train=AddStaticVehicleEx(537,1515.0,-1720.0,16.0,0.0,1,1,-1,false);
    AddStaticVehicleEx(520,1518.0,-1720.0,14.0,0.0,1,1,-1,false);
    AddStaticVehicleEx(411,1521.0,-1720.0,13.5,0.0,1,1,-1,false);
    return 1;
}
public OnPlayerCommandText(playerid,cmdtext[]) {
    if(strcmp(cmdtext,"/train_speed"))return 0;
    new message[64];
    format(message,sizeof(message),"ZGTA_TRAIN_SPEED %.6f",GetVehicleTrainSpeed(train));
    SendClientMessage(playerid,-1,message);
    printf("%s",message);
    return 1;
}
