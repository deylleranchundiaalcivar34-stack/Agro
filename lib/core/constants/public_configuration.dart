/// Configuración pública del cliente. Nunca agregar claves de servicio o Gemini.
/// dart-define (también en CI) tiene prioridad sobre estos valores de Agro.
abstract final class PublicConfiguration {
  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://tatxjpawpldvlfsxozxd.supabase.co',
  );
  static const supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InRhdHhqcGF3cGxkdmxmc3hvenhkIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTI3NTU3ODMsImV4cCI6MjEwODMzMTc4M30.z_BlEtMbi4hPDN_zm7ZRXy9hCSvIHX2HfEo5DIfkpek',
  );
}
