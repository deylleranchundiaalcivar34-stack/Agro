import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createAnalyticsHandler } from "./handler.ts";

Deno.serve(createAnalyticsHandler({ getEnv: (key) => Deno.env.get(key) }));
