# Brief: first run, Home, Downloads, Add, details, queue (Flutter)

Owns: `lib/features/{onboarding,home,downloads,add,details,queue,permissions}` and their tests.
Boards: O1 to O4, H1 to H7, R1, D1 to D26, A1 to A16, I1 to I13 (torrent boards excluded), Q1 to Q7, E1 to E10, M permissions and battery help.
Behaviour: study `03` sections 2 and 5 for the matching flows (F-numbers for add, pause, remove, fix, schedule).
Order, committing after each: shared `DownloadRow` with every R1 state; Downloads list, tabs, search, sort, selection, menu, undo; Home with the smart bar; Add sheet, checking, duplicate, many links, sign in, editor; details with part map; Fix sheet driven only by the error table; queue, schedule, why not running; first run and permissions.
Rules: the list never jumps when progress arrives. Undo uses the snack bar with its time ring. Battery text says it is used only for downloads (D5). Torrent links show "Coming soon" (D7).
