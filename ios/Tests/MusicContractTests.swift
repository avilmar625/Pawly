import Foundation

@main
struct MusicContractTests {
    static func main() {
        let link = "https://music.apple.com/es/album/example/123?i=456"
        let song = PawlySong(title: "Canción — Artista", raw: link)!
        let caption = "Un paseo\npor el parque"
        let (body, decoded) = PawlySong.split(caption + "\n" + song.lines)
        precondition(body == caption && decoded?.url == song.url && decoded?.title == song.title)
        for raw in ["http://music.apple.com/es/song/1", "https://music.apple.com.example.org/song/1",
                    "https://other@music.apple.com/song/1", "https://music.apple.com:444/song/1",
                    "https://music.apple.com/song/1#test", "https://music.apple.com/es/artist/1"]
        {
            let text = caption + "\n🎵 Test\n" + raw
            precondition(PawlySong.split(text).0 == text && PawlySong.split(text).1 == nil)
        }
        precondition(PawlySong(title: "A\nB", raw: link)?.title == "A B")
        print("Music post encoding and provider URL cases passed")
    }
}
