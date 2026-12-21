import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createSendPushHandler } from "./handler.ts";

Deno.serve(createSendPushHandler({ getEnv: (key) => Deno.env.get(key) }));
