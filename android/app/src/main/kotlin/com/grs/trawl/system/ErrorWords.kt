package com.grs.trawl.system

/** The words of `lib/core/errors/error_table.dart`, for notifications. A test keeps the two the same. */
object ErrorWords {
    class Words(val title: String, val message: String, val variants: Map<String, String> = emptyMap())

    val table: Map<String, Words> = mapOf(
        "E-01" to Words("No internet", "No internet. Trawl will carry on when you are back online."),
        "E-02" to Words("Waiting for Wi-Fi", "Waiting for Wi-Fi."),
        "E-16a" to Words("Site not answering", "The site is not answering. Trying again.", variants = mapOf("giveUp" to "The site did not answer after several tries.")),
        "E-16b" to Words("Download stalled", "Download stalled. Trawl is reconnecting."),
        "E-21" to Words("Site not found", "Can't find this website. Check the link, or your internet."),
        "E-22" to Words("Connection lost", "Connection lost. Trawl will try again."),
        "E-23" to Words("Certificate not trusted", "This site's security certificate can't be trusted, so Trawl stopped."),
        "E-17a" to Words("Link goes in circles", "This link keeps sending Trawl in circles."),
        "E-17b" to Words("Less secure link", "This link moves from a secure to a non-secure connection. Continue?"),
        "E-47" to Words("Mobile data", "This file is {size}. Download it on mobile data?", variants = mapOf("roaming" to "Waiting. Mobile data is blocked while roaming.", "limit" to "Daily data limit reached. Resumes tomorrow.")),
        "E-08" to Words("Sign-in needed", "This file needs a sign-in."),
        "E-24" to Words("Proxy sign-in needed", "Your proxy needs a user name and password."),
        "E-05" to Words("Link expired", "This link has expired or isn't allowed any more.", variants = mapOf("gone" to "This link has expired.")),
        "E-25" to Words("File not found", "The server says this file isn't there any more."),
        "E-26" to Words("File changed", "The file on the server changed, so Trawl needs to start again."),
        "E-10" to Words("Few connections allowed", "The site allows few connections. Using {n} at a time.", variants = mapOf("giveUp" to "The site is busy. Trawl will try again later.")),
        "E-27" to Words("Server problem", "The server has a problem. Trawl will try again.", variants = mapOf("giveUp" to "The server kept failing. Try again later.")),
        "E-28" to Words("Unusable answer", "The server answered in a way Trawl can't use (code {code})."),
        "E-07" to Words("Cannot continue", "This site can't continue a download where it stopped. Starting over means downloading everything again."),
        "E-29" to Words("Size unknown", "{n} MB so far"),
        "E-30" to Words("Wrong part received", "The server sent the wrong part of the file. Trawl stopped to avoid damaging it."),
        "E-31" to Words("Ending early", "The download keeps ending early."),
        "E-06" to Words("File changed", "The file on the server has changed since you started. The parts you have no longer match."),
        "E-09" to Words("Not a file", "This link opens a web page, not a file."),
        "E-32" to Words("Different file type", "Saved as {name}. The site said {type}, the contents look like {type2}."),
        "E-33" to Words("Compressed file", ""),
        "E-35" to Words("Not a web link", "That doesn't look like a web link.", variants = mapOf("scheme" to "Trawl can't download {scheme} links.")),
        "E-36" to Words("Name cleaned up", "Saved as {clean name}."),
        "E-37" to Words("Name shortened", "The long name was shortened."),
        "E-38" to Words("Name chosen", "The site gave no name, so Trawl used {name}."),
        "E-18" to Words("Name already used", "A file called {name} is already here."),
        "E-03" to Words("Not enough space", "Not enough space. This download needs {size}, and {free} is free."),
        "E-04" to Words("File too big", "This storage can't hold files over 4 GB. Choose another folder."),
        "E-14" to Words("Cannot write to folder", "Trawl can't write to your download folder any more."),
        "E-39" to Words("SD card missing", "The SD card isn't there. Put it back to carry on."),
        "E-40" to Words("Partial file deleted", "The partly downloaded file was deleted."),
        "E-41" to Words("One connection only", "This folder can't take a download in pieces. Trawl is using one connection."),
        "E-42" to Words("Cannot create file", "Trawl can't create the file in this folder."),
        "E-60" to Words("Write failed", "Trawl couldn't write to this file."),
        "E-43" to Words("Partial file lost", "The partly downloaded file was lost. Starting again."),
        "E-19" to Words("Notifications off", "Notifications are off, so you won't see progress. Downloads still work.", variants = mapOf("alarm" to "Exact start time isn't allowed. Trawl will start within about 10 minutes of the set time.")),
        "E-20" to Words("Trawl was stopped", "Trawl was stopped. Tap to carry on."),
        "E-44" to Words("Phone stops Trawl", "Your phone is stopping Trawl in the background."),
        "E-45" to Words("Paused by Android", "Android pauses long background downloads. Open Trawl to continue."),
        "E-46" to Words("Could not start", "Trawl couldn't start in the background. Open it to carry on."),
        "E-61" to Words("List was reset", "Trawl's list was reset. Your files are safe."),
        "E-48" to Words("Paused for battery", "Paused to save battery. Resumes when you charge."),
        "E-11" to Words("Copy-protected", "This video is copy-protected, so Trawl can't download it."),
        "E-50" to Words("No key for this video", "Trawl couldn't get the key to unlock this video."),
        "E-12" to Words("Missing piece", "Part {n} of this video is missing on the server."),
        "E-13" to Words("Could not join pieces", "Trawl couldn't join the video pieces. The pieces are kept.", variants = mapOf("fallback" to "Saved as a .ts file because converting to MP4 failed.")),
        "E-51" to Words("Cannot make an MP4", "This video's format can't go into an MP4."),
        "E-52" to Words("Live stream", "This is a live stream. Trawl can't save live streams yet."),
        "E-53" to Words("Playlist unreadable", "Trawl can't read this video's playlist."),
        "E-15" to Words("Checksum does not match", "The file doesn't match its checksum. It may be damaged."),
        "E-54" to Words("Wrong checksum length", "That checksum isn't the right length."),
        "E-59" to Words("Invalid header", "This header isn't valid."),
        "E-55" to Words("Torrent not found", "Trawl couldn't find this torrent's details. It may be dead."),
        "E-56" to Words("Nobody sharing", "Nobody is sharing this right now. Trawl will keep looking."),
        "E-57" to Words("Using Trawl space", "Downloading in Trawl's own space, then moving to your folder when done."),
        "E-58" to Words("Invalid torrent", "That torrent file or magnet link isn't valid."),
        "E-62" to Words("Newer backup", "Update Trawl to restore this file."),
        "E-63" to Words("Wrong password", "That password is not right."),
        "E-64" to Words("Not a backup", "This file isn't a Trawl backup, or it is damaged."),
        "E-65" to Words("No links", "There are no links in that file."),
        "E-66" to Words("Not allowed by the site", "This site asks apps not to read that page."),
        "E-67" to Words("Not a web page", "That address is not a web page."),
    )

    private val unknown = Words("Something went wrong", "Something went wrong inside Trawl")

    fun of(id: String?): Words = table[id] ?: unknown

    /** The message with its `{placeholders}` filled. One with no value stays as written. */
    fun fill(template: String, args: Map<String, String>): String =
        // Android's regex engine, unlike the JVM's, rejects a bare closing brace.
        Regex("\\{([^}]+)\\}").replace(template) { m ->
            val k = m.groupValues[1]
            val v = args[k] ?: return@replace m.value
            val bytes = if (k == "size" || k == "free") v.toLongOrNull() else null
            if (bytes == null) v else Format.bytes(bytes)
        }
}
