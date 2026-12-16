# Gemini product recognition

The Flutter form compresses the selected photo and invokes the protected Supabase
Edge Function named recognize-product. The function checks the user session and
uses Gemini 3.5 Flash-Lite first, then falls back to Gemini 3.8 Flash after overload or timeout. GEMINI_API_KEY stays in Supabase and is not stored in the
Flutter APK or its .env file.

## Activate the function

The Gemini API key has already been added to Supabase; do not set it again. A project owner or an
authorized collaborator must deploy the Edge Function once:

1. Install the Supabase CLI for Windows: https://supabase.com/docs/guides/local-development/cli/getting-started
2. Open a terminal in the Agro project folder and run:

   ```powershell
   supabase login
   supabase link --project-ref tatxjpawpldvlfsxozxd
   supabase functions deploy recognize-product --project-ref tatxjpawpldvlfsxozxd
   ```

3. Run the local Flutter app with flutter run. It calls the hosted Supabase
   function, so the local app does not need the Gemini key.

The function requires an authenticated user. It returns a separate error when
Supabase or Gemini cannot analyze the image.


