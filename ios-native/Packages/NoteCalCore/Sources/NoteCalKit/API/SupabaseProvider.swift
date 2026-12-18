import Foundation
import NoteCalCore
import Supabase

public enum SupabaseProvider {
    public static func makeClient(config: NoteCalConfig, session: URLSession = .shared) -> SupabaseClient {
        SupabaseClient(
            supabaseURL: config.supabaseURL,
            supabaseKey: config.supabaseAnonKey,
            options: SupabaseClientOptions(
                db: .init(encoder: NoteCalJSON.encoder, decoder: NoteCalJSON.decoder),
                global: .init(session: session)
            )
        )
    }
}
