function optional(read, fallback) {
    try {
        return read() ?? fallback;
    } catch (_) {
        return fallback;
    }
}

function run() {
    const music = Application("com.apple.Music");
    const playlists = [];
    const tracks = Object.create(null);
    const sources = music.userPlaylists;

    for (const playlist of sources()) {
        if (!optional(() => playlist.visible(), true) || optional(() => playlist.specialKind(), "") === "folder") continue;
        const items = playlist.tracks;
        const keys = items.persistentID();
        if (!keys.length) continue;

        const names = items.name();
        const artists = optional(() => items.artist(), []);
        const kinds = optional(() => items.kind(), []);
        const mediaKinds = optional(() => items.mediaKind(), []);
        const statuses = optional(() => items.cloudStatus(), []);
        const playCounts = optional(() => items.playedCount(), []);
        const dates = optional(() => items.playedDate(), []);
        const disliked = optional(() => items.disliked(), []);
        const enabled = optional(() => items.enabled(), []);

        const files = playlist.fileTracks;
        const fileKeys = optional(() => files.persistentID(), []);
        let locations = [];
        if (fileKeys.length) {
            try {
                locations = files.location();
            } catch (_) {
                locations = files().map(track => {
                    try { return track.location(); } catch (_) { return null; }
                });
            }
        }
        const paths = new Map(fileKeys.map((key, index) => [key, locations[index]]));

        const songKeys = [];
        keys.forEach((key, index) => {
            if (mediaKinds[index] && mediaKinds[index] !== "song") return;
            songKeys.push(key);
            if (tracks[key]) return;
            const location = paths.get(key);
            tracks[key] = {
                name: names[index], artist: artists[index], kind: kinds[index],
                playCount: playCounts[index], lastPlayed: dates[index],
                disliked: disliked[index], disabled: enabled[index] === false,
                path: location && statuses[index] && statuses[index] !== "subscription" ? String(location) : null
            };
        });
        if (songKeys.length) {
            playlists.push({ key: playlist.persistentID(), name: playlist.name(), tracks: songKeys });
        }
    }
    return JSON.stringify({ version: music.version(), tracks, playlists });
}
