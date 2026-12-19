import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";

const { currentKey, isCider, sameSong } = functions("shell/services/Media.qml", ["currentKey", "isCider", "sameSong"], {});
const player = { identity:"Cider", dbusName:"org.mpris.MediaPlayer2.cider", trackArtist:"Example", trackTitle:"Slow Tide", metadata:{"mpris:trackid":"/song/1"} };

test("Cider matching ignores blank and unrelated players", () => {
    expect(isCider(player)).toBe(true);
    expect(isCider({ dbusName:player.dbusName + ".instance123" })).toBe(true);
    expect(isCider(null)).toBe(false);
    expect(isCider({identity:"Not Cider", dbusName:"org.mpris.MediaPlayer2.chromium"})).toBe(false);
});

test("ignore late API replies for songs with a different artist, title, album or player", () => {
    const song = {title:"Slow Tide",artist:"Example"};
    expect(sameSong(player, song)).toBe(true);
    expect(sameSong(player, {...song, artist:"Cover Artist"})).toBe(false);
    expect(sameSong(player, {...song, title:"Next"})).toBe(false);
    expect(sameSong(player,null)).toBe(false);
    for (const change of [{metadata:{"mpris:trackid":"/song/2"}},{trackAlbum:"Live"},{dbusName:"other"}])
        expect(currentKey({...player,...change})).not.toEqual(currentKey(player));
});
