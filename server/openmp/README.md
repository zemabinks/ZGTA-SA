# Optional original vehicle exit animation relay

`zgta_exit_animation_sync.pwn` is an independently written open.mp filterscript for servers that allow ZGTA:SA native clients. It relays the original San Andreas car rollout animation to other players when a driver or passenger actually exits a vehicle and the exiting client reports animation 1052 or 1053. It does not change the exiting player's local animation or require game assets on the server.

Compile the Pawn source with your open.mp includes, put the resulting `.amx` in the server's `filterscripts` folder, and add `"filterscripts/zgta_exit_animation_sync"` to `pawn.side_scripts` in `config.json`. Keep any existing side scripts in that list. Remove the entry to disable the relay. The script runs only in the short window after a vehicle exit and sends each recognized animation once.

On an owned open.mp server, a native iPhone client's left-side moving exit was verified to show the rollout on a stock SA-MP 0.3.7 PC observer with this relay. The same observer snapped upright without it. Right-side rollout is implemented but has not yet been visually verified, and servers that do not install this optional component may still show the stock-client snap. This does not establish full gameplay parity with SA-MP or GTA San Andreas.
