# Privacy and storage

You can read the whole library without an account. There are no ads, analytics packages or tracking identifiers.

- **Reading.** Hanzi stores a local journal of openings, bookmarks, removals and recall ratings under Application Support. A record contains a random event identifier, time, action, the written term and an optional rating. Your device’s normal backup settings apply.
- **Photos.** The system picker gives Hanzi the image you choose. Apple Vision reads it on the phone. Hanzi uses the image and text in the current screen and saves neither in your journal. Items you open from the results become ordinary reading history. The system can fetch an original photo from your own iCloud library.
- **Listening.** The system Mandarin voice speaks text. No microphone is used. Additional system voices can require a download.
- **Vapor.** If you sign in, the app asks vapor.town for a short-lived device challenge. You approve the named device on Vapor’s own page. Vapor handles your email address and account. Hanzi receives an identifier, requests revocation of the device credential and discards the credential. If the request cannot be confirmed, check your connected devices in Vapor. The identifier selects a separate local journal. On sign-out you return to the guest notebook. Signing out leaves saved notebooks on the device. These profiles are for switching reading history on your phone, with the device lock providing access control.
- **Backups.** There is no server copy of your progress in Hanzi. Export in Notebook → Settings before moving devices or deleting the app. The JSON file is readable by anyone who can access it. Import merges events by their identifiers. You choose the storage provider in Files.
- **Library.** Check for updates makes a request to raw.githubusercontent.com for a public manifest and changed data files. The request contains no sign-in, notebook, query or reading selection. GitHub can receive normal connection information such as the request time and IP address. A failed check leaves the previous edition usable.
- **References.** Tapping a historical reference opens its source in a browser. The URL identifies the character or dictionary entry. Visiting the repository opens GitHub.

Delete the app to remove its local files. This leaves separately exported files, system backups and your Vapor account intact. For problems with an entry, [report the term and a public reference](https://github.com/vaportown/hanzi/issues). Keep personal photos, contact information and notebook exports out of public issues.
