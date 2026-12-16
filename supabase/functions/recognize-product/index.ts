import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const PRIMARY_MODEL = "gemini-3.5-flash-lite";
const FALLBACK_MODEL = "gemini-3.8-flash";
const MAX_IMAGE_BYTES = 4 * 1024 * 1024;
const MAX_IMAGE_BASE64_LENGTH = Math.ceil(MAX_IMAGE_BYTES / 3) * 4;
const MAX_BODY_BYTES = 6_000_000;

function reply(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

function noProduct(reason = "") {
  return {
    isProduct: false,
    productName: "",
    category: "Otros",
    description: "",
    confidence: 0,
    reason,
  };
}

function providerMessage(body: string): string {
  try {
    const parsed = JSON.parse(body);
    return typeof parsed?.error?.message === "string"
      ? parsed.error.message.slice(0, 300)
      : "No provider detail returned.";
  } catch (_) {
    return "No provider detail returned.";
  }
}

function interactionOutputText(interaction: unknown): string {
  if (!interaction || typeof interaction !== "object") return "";
  const record = interaction as Record<string, unknown>;
  if (typeof record.output_text === "string" && record.output_text.trim()) {
    return record.output_text.trim();
  }
  if (!Array.isArray(record.steps)) return "";

  const textParts: string[] = [];
  for (const step of record.steps) {
    if (!step || typeof step !== "object") continue;
    const stepRecord = step as Record<string, unknown>;
    if (stepRecord.type !== "model_output" || !Array.isArray(stepRecord.content)) {
      continue;
    }
    for (const part of stepRecord.content) {
      if (!part || typeof part !== "object") continue;
      const partRecord = part as Record<string, unknown>;
      if (partRecord.type === "text" && typeof partRecord.text === "string") {
        textParts.push(partRecord.text);
      }
    }
  }
  return textParts.join("\n").trim();
}

function isTimeoutError(error: unknown): boolean {
  return error instanceof Error && (error.name === "TimeoutError" || error.name === "AbortError");
}

async function callGemini(
  model: string,
  prompt: string,
  schema: Record<string, unknown>,
  imageBase64: string,
  apiKey: string,
): Promise<Response> {
  return await fetch("https://generativelanguage.googleapis.com/v1beta/interactions", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-goog-api-key": apiKey,
      "Api-Revision": "2026-05-20",
    },
    body: JSON.stringify({
      model,
      input: [
        { type: "text", text: prompt },
        { type: "image", data: imageBase64, mime_type: "image/jpeg" },
      ],
      generation_config: {
        thinking_level: model === PRIMARY_MODEL ? "minimal" : "low",
      },
      response_format: {
        type: "text",
        mime_type: "application/json",
        schema,
      },
    }),
    signal: AbortSignal.timeout(20_000),
  });
}

async function callPrimaryWithBackoff(
  prompt: string,
  schema: Record<string, unknown>,
  imageBase64: string,
  apiKey: string,
): Promise<Response> {
  for (let attempt = 0; attempt < 3; attempt++) {
    const response = await callGemini(
      PRIMARY_MODEL,
      prompt,
      schema,
      imageBase64,
      apiKey,
    );
    if (response.status !== 503 || attempt === 2) return response;

    const requestedDelay = Number(response.headers.get("retry-after")) * 1000;
    const fallbackDelay = 800 * (2 ** attempt) + Math.floor(Math.random() * 400);
    const delayMs = Math.min(
      5000,
      Number.isFinite(requestedDelay) && requestedDelay > 0
        ? requestedDelay
        : fallbackDelay,
    );
    await response.body?.cancel();
    await new Promise((resolve) => setTimeout(resolve, delayMs));
  }
  throw new Error("Primary model retry loop ended unexpectedly.");
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (request.method !== "POST") return reply(405, { error: "Method not allowed." });

  const authorization = request.headers.get("Authorization");
  if (!authorization || !/^Bearer \S+$/i.test(authorization)) {
    return reply(401, { error: "Sign in to analyze a photo." });
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ??
    Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
  const geminiKey = Deno.env.get("GEMINI_API_KEY");
  if (!supabaseUrl || !anonKey || !geminiKey) {
    return reply(503, { error: "GEMINI_API_KEY or Supabase configuration is missing." });
  }

  try {
    const identity = await fetch(supabaseUrl + "/auth/v1/user", {
      headers: { apikey: anonKey, Authorization: authorization },
      signal: AbortSignal.timeout(7000),
    });
    if (!identity.ok) {
      return reply(identity.status === 401 ? 401 : 503, {
        error: identity.status === 401
          ? "Session expired. Sign in again."
          : "Could not verify the user session.",
      });
    }
    const user = await identity.json();
    if (typeof user?.id !== "string" || user.is_anonymous === true) {
      return reply(401, { error: "Sign in to analyze a photo." });
    }
  } catch (_) {
    return reply(503, { error: "Could not verify the user session." });
  }

  if (Number(request.headers.get("content-length") ?? "0") > MAX_BODY_BYTES) {
    return reply(413, { error: "The image is too large." });
  }
  let payload: Record<string, unknown>;
  try {
    const reader = request.body?.getReader();
    if (!reader) return reply(400, { error: "Request body must be JSON." });
    const parts: Uint8Array[] = [];
    let size = 0;
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > MAX_BODY_BYTES) {
        await reader.cancel();
        return reply(413, { error: "The image is too large." });
      }
      parts.push(value);
    }
    const body = new Uint8Array(size);
    let offset = 0;
    for (const part of parts) {
      body.set(part, offset);
      offset += part.byteLength;
    }
    const parsed = JSON.parse(new TextDecoder().decode(body));
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return reply(400, { error: "Invalid request body." });
    }
    payload = parsed as Record<string, unknown>;
  } catch (_) {
    return reply(400, { error: "Request body must be JSON." });
  }

  const imageBase64 = payload.imageBase64;
  if (
    payload.mimeType !== "image/jpeg" || typeof imageBase64 !== "string" ||
    imageBase64.length === 0 || imageBase64.length > MAX_IMAGE_BASE64_LENGTH ||
    imageBase64.length % 4 !== 0 ||
    !/^[A-Za-z0-9+/]+={0,2}$/.test(imageBase64)
  ) {
    return reply(400, { error: "Image is invalid or too large." });
  }
  const padding = imageBase64.endsWith("==") ? 2 : imageBase64.endsWith("=") ? 1 : 0;
  if (imageBase64.length / 4 * 3 - padding > MAX_IMAGE_BYTES) {
    return reply(413, { error: "The image is too large." });
  }

  // La reserva es atómica en Postgres y usa el JWT del usuario, no una clave de servicio.
  try {
    const reservation = await fetch(
      supabaseUrl + "/rest/v1/rpc/agro_reservar_reconocimiento_producto",
      {
        method: "POST",
        headers: {
          apikey: anonKey,
          Authorization: authorization,
          "Content-Type": "application/json",
        },
        body: "{}",
        signal: AbortSignal.timeout(7000),
      },
    );
    if (!reservation.ok) {
      console.error("Recognition quota could not be checked.", reservation.status);
      return reply(503, { error: "Recognition quota is unavailable." });
    }
    if (await reservation.json() !== true) {
      return reply(429, { error: "Too many image analyses. Try again in a minute." });
    }
  } catch (_) {
    return reply(503, { error: "Recognition quota is unavailable." });
  }

  const prompt = [
    "Identify the main agricultural product visible in the image. Respond in Spanish.",
    "If the image shows only a person, landscape, animal, vehicle, or unrelated object,",
    "set is_agricultural_product=false. Do not invent a product.",
    "For fruit, use its common Spanish name: banana may be called guineo or banano in Ecuador;",
    "an elongated green cooking banana is platano; an apple is manzana. These all belong to Frutas.",
    "Provide the specific common name and exactly one category from: Frutas, Hortalizas,",
    "Tuberculos, Granos, Legumbres, Otros. Examples: guineo, banano, platano, manzana,",
    "naranja, limon and aguacate are Frutas; tomate, cebolla, zanahoria and pimiento are",
    "Hortalizas; papa and yuca are Tuberculos; arroz and maiz are Granos; frejol and lenteja",
    "are Legumbres.",
    "Describe only visible characteristics. Do not invent price, amount, weight,",
    "freshness, quality, origin, or conditions that cannot be verified visually.",
    "Estimate confidence from 0 to 1 as visual certainty, not a measured probability.",
  ].join(" ");
  const schema = {
    type: "object",
    properties: {
      is_agricultural_product: { type: "boolean" },
      product_name: { type: "string" },
      category: { type: "string" },
      description: { type: "string" },
      confidence: { type: "number" },
      reason: { type: "string" },
    },
    required: [
      "is_agricultural_product", "product_name", "category",
      "description", "confidence", "reason",
    ],
  };

  let activeModel = PRIMARY_MODEL;
  try {
    let geminiResponse: Response | undefined;
    let primaryTimedOut = false;
    try {
      geminiResponse = await callPrimaryWithBackoff(
        prompt,
        schema,
        imageBase64,
        geminiKey,
      );
    } catch (error) {
      if (!isTimeoutError(error)) throw error;
      primaryTimedOut = true;
      console.warn("Primary Gemini model timed out; switching to fallback.", {
        model: PRIMARY_MODEL,
      });
    }

    let modelUsed = PRIMARY_MODEL;
    if (primaryTimedOut || (geminiResponse?.status === 503 || geminiResponse?.status === 429)) {
      if ((geminiResponse?.status === 503 || geminiResponse?.status === 429)) {
        const primaryError = await geminiResponse.text();
        console.warn("Primary Gemini model overloaded; switching to fallback.", {
          model: PRIMARY_MODEL,
          status: 503,
          providerMessage: providerMessage(primaryError),
        });
      }
      modelUsed = FALLBACK_MODEL;
      activeModel = FALLBACK_MODEL;
      geminiResponse = await callGemini(
        FALLBACK_MODEL,
        prompt,
        schema,
        imageBase64,
        geminiKey,
      );
    }
    if (!geminiResponse) throw new Error("Gemini returned no response.");

    if (!geminiResponse.ok) {
      const body = await geminiResponse.text();
      const detail = providerMessage(body);
      console.error("Gemini request failed.", {
        model: modelUsed,
        status: geminiResponse.status,
        providerMessage: detail,
      });
      if (geminiResponse.status === 503) {
        return reply(503, {
          error: "Gemini is temporarily overloaded after retrying both models. Try again shortly.",
          model: modelUsed,
        });
      }
      if (geminiResponse.status === 429) {
        return reply(429, {
          error: "Gemini request limit reached. Try again later.",
        });
      }
      if (geminiResponse.status === 400 || geminiResponse.status === 401 ||
        geminiResponse.status === 403 || geminiResponse.status === 404) {
        return reply(502, {
          error: "Gemini rejected the request. Check the API key, model, and request format.",
          model: modelUsed,
        });
      }
      return reply(502, {
        error: "Gemini could not analyze the image.",
        model: modelUsed,
      });
    }

    const interaction = await geminiResponse.json();
    const outputText = interactionOutputText(interaction);
    if (!outputText) {
      const steps = interaction && typeof interaction === "object" &&
          Array.isArray((interaction as Record<string, unknown>).steps)
        ? ((interaction as Record<string, unknown>).steps as unknown[])
          .map((step) => step && typeof step === "object"
            ? (step as Record<string, unknown>).type
            : "unknown")
        : [];
      console.error("Gemini completed without readable model text.", {
        model: modelUsed,
        status: interaction && typeof interaction === "object"
          ? (interaction as Record<string, unknown>).status
          : "unknown",
        stepTypes: steps,
      });
      return reply(502, {
        error: "Gemini responded, but its text was not found in the API response.",
        model: modelUsed,
      });
    }

    const jsonText = outputText
      .replace(/^\s*```(?:json)?\s*/i, "")
      .replace(/\s*```\s*$/, "");
    const result = JSON.parse(jsonText);
    if (result.is_agricultural_product !== true) {
      return reply(200, noProduct(
        typeof result.reason === "string" ? result.reason : "",
      ));
    }
    const productName = typeof result.product_name === "string"
      ? result.product_name.trim().slice(0, 80)
      : "";
    if (!productName) return reply(200, noProduct("Product not identified."));

    const confidence = typeof result.confidence === "number" &&
        Number.isFinite(result.confidence)
      ? Math.min(1, Math.max(0, result.confidence))
      : 0;
    const normalizedName = productName.toLocaleLowerCase("es").normalize("NFD")
      .replace(/[\u0300-\u036f]/g, "");
    const categoryFromName =
      /\b(guineo|banano|banana|platano|manzana|naranja|limon|mango|aguacate|papaya|pina|pera|uva|sandia|melon|frutilla|fresa)\b/.test(normalizedName)
        ? "Frutas"
        : /\b(papa|yuca|camote|olluco|malanga)\b/.test(normalizedName)
        ? "Tuberculos"
        : /\b(arroz|maiz|trigo|cebada|quinua|avena|cafe)\b/.test(normalizedName)
        ? "Granos"
        : /\b(frejol|frijol|lenteja|arveja|garbanzo|haba)\b/.test(normalizedName)
        ? "Legumbres"
        : /\b(tomate|cebolla|zanahoria|pimiento|lechuga|brocoli|pepino|coliflor|ajo)\b/.test(normalizedName)
        ? "Hortalizas"
        : "Otros";
    const returnedCategory = typeof result.category === "string"
      ? result.category.trim().slice(0, 40)
      : "";
    const allowedCategories = new Set([
      "Frutas", "Hortalizas", "Tuberculos", "Granos", "Legumbres", "Otros",
    ]);
    const category = categoryFromName !== "Otros"
      ? categoryFromName
      : allowedCategories.has(returnedCategory)
      ? returnedCategory
      : "Otros";

    return reply(200, {
      isProduct: true,
      productName,
      category,
      description: typeof result.description === "string"
        ? result.description.trim().slice(0, 350)
        : "",
      confidence,
      reason: "",
    });
  } catch (error) {
    console.error("Gemini recognition failed:", error);
    if (isTimeoutError(error)) {
      return reply(504, {
        error: `${activeModel} timed out while analyzing the image. Please retry.`,
      });
    }
    return reply(502, { error: "Could not complete Gemini image analysis." });
  }
});
