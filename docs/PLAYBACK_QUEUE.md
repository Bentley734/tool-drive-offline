# Editing the upcoming queue (development)

Mac and iPhone/iPad players now offer **Edit upcoming queue** in the tracklist.
Choose **Remove <track>** to skip one upcoming entry, or **Clear upcoming tracks**
to end this session after the current track. The current entry and entries before its current queue position cannot be removed
through these controls. Windows and Apple TV do not expose this UI.

Edits affect only the current in-memory playback queue. They do not delete audio,
change Plex metadata, rewrite saved manifests, alter preferred editions or change
the album's original sequence. Playing the original album/recording again restores
its full tracklist.

The current item continues playing with the same cover and position. Next controls
and system queue counts update to match the edited list. If playback advances before
you tap Remove, the native player protects whichever entry is now current. A queued
command from an older queue or earlier edit is ignored rather than applied to another
song. Empty clears and invalid positions have no effect.

This applies to normal, shuffled, studio, live and saved queues on Mac/iPhone/iPad.
These controls do not establish gapless playback; decoder transitions and physical
remote-control/accessibility behavior still need platform-specific validation.


## Reorder and undo

Use **Earlier** or **Later** beside an upcoming entry to move it one position. The
first upcoming entry cannot move before the current item; the last cannot move past
the end. The native player also rejects invalid positions and stale commands.

**Undo last queue edit** restores the tracklist immediately before the most recent
remove, clear or reorder. It is single-level: another edit replaces the undo snapshot,
and Undo consumes it without offering Redo. Invalid/no-op commands keep the snapshot.
Undo is discarded when the current track changes, playback stops or a new queue is
loaded. Merely pausing, seeking or reloading the same current entry does not discard it.
The button is disabled when no valid snapshot remains.

Undo changes only the queue. It does not rewind, restart or automatically advance the
current audio. Restored tracks become available to Next as usual. Every valid edit
and undo gets a new command revision; artwork stays attached to the same queue.
These controls are temporary and never rewrite source metadata, downloads or Plex.
