# Set up the 4K pack (optional)

The 4K pack is free and made by **qmqz**. It is separate from Player. Only the Download & Install button starts a transfer. Without it the game still plays in HD; with it, backgrounds, menus, text boxes, battle arenas and more get sharper. You can skip this page and set it up any time.

## Install from HD Backgrounds

Open **`HD Backgrounds.cmd`** and choose **Download & Install 4K Pack**. Choose a new folder outside Player. The button shows the Cloudflare download size. Player checks free space and can reuse a verified LOD-4K-Pack.zip in Downloads, the chosen folder or its parent. To resume a transfer, choose the same folder again.

Player opens only the outer ZIP. After all files verify, it removes its temporary download and selects the verified switches. Click **Save** to remember this folder and your choices. Your own ZIP stays untouched. If you already have an extracted pack, use Browse instead.

## Manual installation

**Space for the original manual download:** about **16 GB to download**, and about **the same again once it is unzipped** (the unpacked pack measures 16.2 GiB: mods 4.70, Disc1-4K 2.61, Discs2-4-4K 8.05, ArenaHD 0.83). Keep roughly **33 GB** free on one drive while you unzip, because the pack's own notes say to allow space for both. You need a ZIP tool that handles very large (ZIP64) files: Windows Explorer and 7-Zip both do.

> **Do not follow the pack's own "Install HD.txt" with this Player.** That file tells you to unpack the pack into the game folder next to `launch.bat`, merging folders, and to keep all its modules on. Player has no `launch.bat`, loads the pack from *where you leave it*, and lets you pick only the parts you want. Merging the pack into the Player folder can cause conflicts. If you already did, see "I already merged the pack" below.

## Manual steps

1. **Download** the pack from the official link first. If it is slow or fails, the same file is shared at two backups, approved by qmqz.
   - Official: https://drive.google.com/drive/folders/1CxU0UhbBCANn4AnsIKWYmYQwGX2cTgZl?usp=drive_link
   - Google Drive backup: https://drive.google.com/file/d/116NG_674djfnOzG64J9LFJxvcxrS74uX/view
   - OneDrive backup: https://1drv.ms/u/c/b3012d88a0f49a69/IQCChYJ-1MfYTKGD2Kwjxk19AUSH_IOK_4qnl7ZhiYafLEo?e=VddH4W
2. **Unzip it to its own folder, outside the Player folder**, for example `D:\LOD 4K Pack`. Unzip the main archive only. Keep the small area ZIPs closed. Do not merge folders.
3. **Open "HD Backgrounds.cmd"** in your Player folder, beside `Play HD.cmd`.
4. **Paste or Browse to the folder that contains `mods`**, `Disc1-4K` and `Discs2-4-4K`, then press **Rescan**. Everything should say "Verified". "Missing" means that part is not in your folder.
5. **Switch on what you want.** All eight switches are off until you switch them on: 4K backgrounds, HD interface and menus, Battle arenas, 4K world map, Field effects and props, Battle spell and light effects, Boss effects and some summons, and Battle screen effects and movies. Hover over a switch, or Tab to it, to read what it does and what it costs. "Turn on all verified" switches on every verified part.
6. **Press Save**, then start **Play HD**. Play Native never uses the pack.

## I already merged the pack into the Player folder

Nothing is lost, and nothing here needs deleting. **Move, do not delete**, and never touch `state\saves` or any mod you added yourself.

1. Close the game.
2. Make a new folder outside Player called `Pack merge backup`.
3. Next to `Play HD.cmd`, if you see `Disc1-4K`, `Discs2-4-4K` or `ArenaHD`, **move** them into `Pack merge backup`.
4. Open `state\mods`. Move into `Pack merge backup` only the files that are **also in the pack's own `mods` folder with the same name and size** (compare against the pack you downloaded). Leave every other file where it is.
5. Run `Repair or Verify.cmd` to check Player's own files, then continue from step 2 above with the pack left in its own folder.
6. Play for a while. When you are happy, you may delete `Pack merge backup` yourself, or keep it.
