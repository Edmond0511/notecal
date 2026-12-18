import Foundation
import Supabase

public enum SupabaseProvider {
    public static func makeClient(config: NoteCalConfig, session: URLSession = .shared) -> SupabaseClient {
        SupabaseClient(
            supabaseURL: config.supabaseURL,
            supabaseKey: config.supabaseAnonKey,
            options: SupabaseClientOptions(global: .init(session: session))
        )
    }
}
