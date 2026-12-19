import { describe, expect, test } from "bun:test";
import { ciderUrl, extractEntry, filterHistory, parseHistory, ytMusicUrl } from "../../shell/services/shazam.mjs";

const sampleA = JSON.stringify({
    id: "id-1",
    timestamp: 1000,
    track: { title: "fly away", subtitle: "VAUNDY", key: "870617632", apple_id: "1890060756", shazam_url: "https://www.shazam.com/track/870617632" },
    original: {
        track: {
            images: { coverarthq: "https://is1-ssl.mzstatic.com/cover.jpg" },
            hub: {
                providers: [
                    { type: "YOUTUBEMUSIC", actions: [{ uri: "https://music.youtube.com/search?q=fly+away+VAUNDY&feature=shazam" }] },
                ],
            },
            sections: [{ metadata: [{ title: "Album", text: "fly away / way out" }] }],
        },
    },
});

const sampleADup = JSON.stringify({
    id: "id-2",
    timestamp: 2000,
    track: { title: "fly away", subtitle: "VAUNDY", key: "870617632", apple_id: "1890060756" },
    original: { track: {} },
});

const sampleB = JSON.stringify({
    id: "id-3",
    timestamp: 1500,
    track: { title: "Kienai Riyuu", subtitle: "WANIMA", key: "899999675" },
});

describe("shazam history parsing and dedupe", () => {
    test("deduplicates by key, preserves cover art & album, sorts newest first", () => {
        const list = parseHistory([sampleA, "not-json", sampleB, sampleADup].join("\n"));
        expect(list.length).toBe(2);
        expect(list[0].title).toBe("fly away");
        expect(list[0].timestamp).toBe(2000);
        expect(list[0].count).toBe(2);
        expect(list[0].coverArt).toBe("https://is1-ssl.mzstatic.com/cover.jpg");
        expect(list[0].album).toBe("fly away / way out");
        expect(list[1].title).toBe("Kienai Riyuu");
        expect(list[1].count).toBe(1);
    });

    test("builds safe Cider and YouTube Music URLs", () => {
        const a = extractEntry(JSON.parse(sampleA));
        const b = extractEntry(JSON.parse(sampleB));
        expect(ciderUrl(a)).toBe("music://play/s/1890060756");
        expect(ciderUrl(b)).toBe("");
        expect(ytMusicUrl(a)).toBe("https://music.youtube.com/search?q=fly+away+VAUNDY&feature=shazam");
        expect(ytMusicUrl(b)).toBe("https://music.youtube.com/search?q=Kienai%20Riyuu%20WANIMA");
    });

    test("filters dictionary across title, artist, and album", () => {
        const list = parseHistory([sampleA, sampleB].join("\n"));
        expect(filterHistory(list, "vaundy").length).toBe(1);
        expect(filterHistory(list, "way out").length).toBe(1);
        expect(filterHistory(list, "wanima").length).toBe(1);
        expect(filterHistory(list, "nonexistent").length).toBe(0);
    });
});

test("Apple song links resolve the song instead of the enclosing album", () => {
    const entry = url => extractEntry({track:{title:"Example",url}});
    expect(ciderUrl(entry("https://music.apple.com/us/album/sample/123456?i=456789"))).toBe("music://play/s/456789");
    expect(ciderUrl(entry("https://music.apple.com/us/song/sample/456789"))).toBe("music://play/s/456789");
    expect(ciderUrl(entry("https://music.apple.com/us/album/sample/123456"))).toBe("");
    expect(ciderUrl(entry("https://music.apple.com.example.org/?i=123456"))).toBe("");
});
