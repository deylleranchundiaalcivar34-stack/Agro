export function selectModels(tertiary?: string): string[] {
  return ["gemini-3.5-flash-lite", "gemini-3.8-flash",
    ...(tertiary === "gemini-3.1-flash-lite" ? [tertiary] : [])];
}

export function assessResult(value: unknown): { status: string; name: string; confidence: number } {
  const uncertain = { status: "uncertain", name: "", confidence: 0 };
  if (!value || typeof value !== "object") return uncertain;
  const result = value as Record<string, unknown>;
  if (result.is_agricultural_product === false) return { ...uncertain, status: "rejected" };
  if (result.is_agricultural_product !== true || result.clear_image !== true ||
    result.product_count !== 1 || typeof result.confidence !== "number" ||
    !Number.isFinite(result.confidence) || result.confidence < 0.8 || result.confidence > 1 ||
    typeof result.product_name !== "string" || result.product_name.trim().length < 3 ||
    result.product_name.length > 80) return uncertain;
  return { status: "accepted", name: result.product_name.trim(), confidence: result.confidence };
}
