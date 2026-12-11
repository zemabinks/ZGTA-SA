// SPDX-License-Identifier: AGPL-3.0-only
// Optional open.mp filterscript for player-initiated GTA SA vehicle exits.
// Some stock SA-MP peers snap a remote player upright when that player's
// vehicle state changes, even when the subsequent on-foot sync names the
// original rollout animation. Relay the observed animation to peers only.
#include <open.mp>

#define EXIT_RELAY_WINDOW_MS (2500)

new bool:ExitRelayPending[MAX_PLAYERS];
new bool:ExitRelaySent[MAX_PLAYERS];
new ExitRelayStarted[MAX_PLAYERS];

stock ExitRelayReset(playerid)
{
    ExitRelayPending[playerid] = false;
    ExitRelaySent[playerid] = false;
    ExitRelayStarted[playerid] = 0;
    return 1;
}

public OnFilterScriptInit()
{
    print("ZGTA:SA original vehicle exit animation relay loaded");
    return 1;
}

public OnPlayerConnect(playerid)
{
    ExitRelayReset(playerid);
    return 1;
}

public OnPlayerDisconnect(playerid, reason)
{
    #pragma unused reason
    ExitRelayReset(playerid);
    return 1;
}

public OnPlayerExitVehicle(playerid, vehicleid)
{
    #pragma unused vehicleid
    ExitRelayStarted[playerid] = GetTickCount();
    ExitRelayPending[playerid] = true;
    ExitRelaySent[playerid] = false;
    return 1;
}

public OnPlayerStateChange(playerid, PLAYER_STATE:newstate, PLAYER_STATE:oldstate)
{
    if (newstate == PLAYER_STATE_ONFOOT &&
        (oldstate == PLAYER_STATE_DRIVER || oldstate == PLAYER_STATE_PASSENGER))
    {
        if (!ExitRelaySent[playerid])
        {
            ExitRelayStarted[playerid] = GetTickCount();
            ExitRelayPending[playerid] = true;
        }
    }
    else if (newstate != PLAYER_STATE_ONFOOT)
    {
        ExitRelayReset(playerid);
    }
    return 1;
}

public OnPlayerUpdate(playerid)
{
    if (!ExitRelayPending[playerid] || ExitRelaySent[playerid]) return 1;
    if (GetPlayerState(playerid) != PLAYER_STATE_ONFOOT ||
        GetTickCount() - ExitRelayStarted[playerid] > EXIT_RELAY_WINDOW_MS)
    {
        ExitRelayReset(playerid);
        return 1;
    }

    new animation = GetPlayerAnimationIndex(playerid);
    if (animation == 1052 || animation == 1053)
    {
        // SYNC_OTHER leaves the exiting player's local animation alone.
        ApplyAnimation(playerid, "PED",
            animation == 1052 ? "CAR_rollout_LHS" : "CAR_rollout_RHS",
            4.1, false, false, false, false, 0, SYNC_OTHER);
        printf("ZGTA_EXIT_RELAY player=%d animation=%d", playerid, animation);
        ExitRelaySent[playerid] = true;
    }
    return 1;
}
