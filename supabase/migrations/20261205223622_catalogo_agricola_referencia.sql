BEGIN;
SET LOCAL lock_timeout = '5s';

CREATE EXTENSION IF NOT EXISTS unaccent WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA extensions;

CREATE FUNCTION public.agro_normalizar_nombre_referencia(p_texto text)
RETURNS text LANGUAGE sql STABLE STRICT
SET search_path = ''
AS $funcion$
  SELECT btrim(regexp_replace(lower(extensions.unaccent(p_texto)), '[^a-z0-9]+', ' ', 'g'))
$funcion$;

CREATE FUNCTION public.agro_fijar_clave_referencia()
RETURNS trigger LANGUAGE plpgsql
SET search_path = ''
AS $funcion$
BEGIN
  NEW.clave_busqueda := public.agro_normalizar_nombre_referencia(NEW.nombre);
  RETURN NEW;
END;
$funcion$;

CREATE TABLE public.productos_referencia (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nombre text NOT NULL CHECK (char_length(btrim(nombre)) BETWEEN 3 AND 120),
  clave_busqueda text NOT NULL UNIQUE CHECK (char_length(clave_busqueda) >= 3),
  id_categoria integer NOT NULL REFERENCES public.categorias_agricolas(id_categoria),
  variedad text,
  nombre_cientifico text,
  fuente text NOT NULL CHECK (btrim(fuente) <> ''),
  fuente_url text,
  nombre_en_fuente text,
  estado text NOT NULL DEFAULT 'pendiente'
    CHECK (estado IN ('pendiente', 'aprobado', 'rechazado'))
);

CREATE TABLE public.alias_producto_referencia (
  id_producto_referencia bigint NOT NULL REFERENCES public.productos_referencia(id) ON DELETE CASCADE,
  nombre text NOT NULL CHECK (char_length(btrim(nombre)) BETWEEN 3 AND 120),
  clave_busqueda text NOT NULL CHECK (char_length(clave_busqueda) >= 3),
  fuente text NOT NULL CHECK (btrim(fuente) <> ''),
  fuente_url text,
  nombre_en_fuente text,
  PRIMARY KEY (id_producto_referencia, clave_busqueda)
);

CREATE TRIGGER productos_referencia_clave
BEFORE INSERT OR UPDATE ON public.productos_referencia
FOR EACH ROW EXECUTE FUNCTION public.agro_fijar_clave_referencia();

CREATE TRIGGER alias_producto_referencia_clave
BEFORE INSERT OR UPDATE ON public.alias_producto_referencia
FOR EACH ROW EXECUTE FUNCTION public.agro_fijar_clave_referencia();

CREATE INDEX productos_referencia_categoria_idx
  ON public.productos_referencia (id_categoria);
CREATE INDEX productos_referencia_prefijo_idx
  ON public.productos_referencia (clave_busqueda text_pattern_ops)
  WHERE estado = 'aprobado';
CREATE INDEX productos_referencia_similitud_idx
  ON public.productos_referencia USING gin (clave_busqueda extensions.gin_trgm_ops)
  WHERE estado = 'aprobado';
CREATE INDEX alias_producto_referencia_prefijo_idx
  ON public.alias_producto_referencia (clave_busqueda text_pattern_ops);
CREATE INDEX alias_producto_referencia_similitud_idx
  ON public.alias_producto_referencia USING gin (clave_busqueda extensions.gin_trgm_ops);

ALTER TABLE public.productos_referencia ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.alias_producto_referencia ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.productos_referencia, public.alias_producto_referencia
  FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.productos_referencia, public.alias_producto_referencia TO authenticated;
REVOKE ALL ON SEQUENCE public.productos_referencia_id_seq FROM PUBLIC, anon, authenticated;

CREATE POLICY productos_referencia_consulta
  ON public.productos_referencia FOR SELECT TO authenticated
  USING (estado = 'aprobado' AND (SELECT auth.uid()) IS NOT NULL);

CREATE POLICY alias_producto_referencia_consulta
  ON public.alias_producto_referencia FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.productos_referencia AS p
    WHERE p.id = id_producto_referencia AND p.estado = 'aprobado'
  ));

REVOKE ALL ON FUNCTION public.agro_fijar_clave_referencia() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.agro_normalizar_nombre_referencia(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.agro_normalizar_nombre_referencia(text) TO authenticated;

CREATE FUNCTION public.agro_buscar_productos_referencia(p_busqueda text)
RETURNS TABLE (nombre text, id_categoria integer, nombre_categoria text)
LANGUAGE sql STABLE SECURITY INVOKER
SET search_path = ''
SET pg_trgm.similarity_threshold = '0.3'
AS $funcion$
  WITH consulta AS MATERIALIZED (
    SELECT public.agro_normalizar_nombre_referencia(left(p_busqueda, 120)) AS clave
  ),
  prefijos AS MATERIALIZED (
    SELECT id, min(prioridad) AS prioridad, 1::real AS similitud
    FROM (
      SELECT p.id, p.clave_busqueda,
             CASE WHEN p.clave_busqueda = q.clave THEN 0
                  WHEN p.clave_busqueda LIKE q.clave || ' %' THEN 2 ELSE 4 END AS prioridad
      FROM consulta AS q
      JOIN public.productos_referencia AS p ON p.clave_busqueda LIKE q.clave || '%'
      WHERE char_length(q.clave) >= 3 AND p.estado = 'aprobado'
      UNION ALL
      SELECT a.id_producto_referencia, a.clave_busqueda,
             CASE WHEN a.clave_busqueda = q.clave THEN 1
                  WHEN a.clave_busqueda LIKE q.clave || ' %' THEN 3 ELSE 5 END
      FROM consulta AS q
      JOIN public.alias_producto_referencia AS a ON a.clave_busqueda LIKE q.clave || '%'
      WHERE char_length(q.clave) >= 3
    ) AS coincidencias
    GROUP BY id
    ORDER BY min(prioridad), min(char_length(clave_busqueda)), min(clave_busqueda), id
    LIMIT 6
  ),
  consulta_complementaria AS MATERIALIZED (
    SELECT clave, char_length(clave) >= 4 AND NOT EXISTS (
      SELECT 1 FROM prefijos WHERE prioridad IN (0, 1)
    ) AS usar_similitud
    FROM consulta
    WHERE char_length(clave) >= 3 AND (SELECT count(*) FROM prefijos) < 6
  ),
  coincidencias_complementarias AS (
    SELECT p.id, CASE WHEN p.clave_busqueda LIKE '%' || q.clave || '%' THEN 6 ELSE 7 END AS prioridad,
           extensions.similarity(p.clave_busqueda, q.clave) AS similitud
    FROM consulta_complementaria AS q
    JOIN public.productos_referencia AS p ON
      p.clave_busqueda LIKE '%' || q.clave || '%' OR
      (q.usar_similitud AND p.clave_busqueda OPERATOR(extensions.%) q.clave)
    WHERE p.estado = 'aprobado'
    UNION ALL
    SELECT a.id_producto_referencia,
           CASE WHEN a.clave_busqueda LIKE '%' || q.clave || '%' THEN 6 ELSE 7 END,
           extensions.similarity(a.clave_busqueda, q.clave)
    FROM consulta_complementaria AS q
    JOIN public.alias_producto_referencia AS a ON
      a.clave_busqueda LIKE '%' || q.clave || '%' OR
      (q.usar_similitud AND a.clave_busqueda OPERATOR(extensions.%) q.clave)
  ),
  complementarias AS (
    SELECT DISTINCT ON (c.id) c.id, c.prioridad, c.similitud
    FROM coincidencias_complementarias AS c
    WHERE NOT EXISTS (SELECT 1 FROM prefijos AS p WHERE p.id = c.id)
    ORDER BY c.id, c.prioridad, c.similitud DESC
  ),
  resultados AS (
    SELECT id, prioridad, similitud FROM prefijos
    UNION ALL
    SELECT id, prioridad, similitud FROM complementarias
  )
  SELECT p.nombre, p.id_categoria, cat.nombre_categoria::text
  FROM resultados AS r
  JOIN public.productos_referencia AS p ON p.id = r.id AND p.estado = 'aprobado'
  JOIN public.categorias_agricolas AS cat ON cat.id_categoria = p.id_categoria
  ORDER BY r.prioridad, r.similitud DESC, char_length(p.clave_busqueda), p.nombre, p.id
  LIMIT 6
$funcion$;

REVOKE ALL ON FUNCTION public.agro_buscar_productos_referencia(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.agro_buscar_productos_referencia(text) TO authenticated;

DO $categorias$
BEGIN
  IF (
    SELECT count(*) = 6 AND count(DISTINCT nombre_categoria) = 6
    FROM public.categorias_agricolas
    WHERE nombre_categoria IN ('Frutas', 'Verduras', 'Café y cacao', 'Tubérculos', 'Granos', 'Legumbres')
  ) IS NOT TRUE THEN
    RAISE EXCEPTION 'Se requieren las seis categorías vigentes de Agro+ para cargar el catálogo';
  END IF;
END;
$categorias$;

-- 42 referencias de Agro+ y 45 adicionales seleccionadas del CSV
-- MAG/SIPA Precios Monitoreados en Mercados Mayoristas, con atribución.
-- Se conservaron los nombres comerciales útiles, sin precios, embalajes ni países de origen.
WITH inventario (categoria, nombre, variedad, fuente, nombre_en_fuente) AS (
  VALUES
  ('Tubérculos', 'Papa', NULL, 'Agro+', NULL),
  ('Tubérculos', 'Papa Superchola', 'Superchola', 'Agro+', NULL),
  ('Tubérculos', 'Melloco', NULL, 'Agro+', NULL),
  ('Tubérculos', 'Yuca', NULL, 'Agro+', NULL),
  ('Tubérculos', 'Camote', NULL, 'Agro+', NULL),
  ('Tubérculos', 'Oca', NULL, 'Agro+', NULL),
  ('Frutas', 'Aguacate', NULL, 'Agro+', NULL),
  ('Frutas', 'Aguacate Hass', 'Hass', 'Agro+', NULL),
  ('Frutas', 'Babaco', NULL, 'Agro+', NULL),
  ('Frutas', 'Banano', NULL, 'Agro+', NULL),
  ('Frutas', 'Granadilla', NULL, 'Agro+', NULL),
  ('Frutas', 'Guanábana', NULL, 'Agro+', NULL),
  ('Frutas', 'Limón', NULL, 'Agro+', NULL),
  ('Frutas', 'Mandarina', NULL, 'Agro+', NULL),
  ('Frutas', 'Mango', NULL, 'Agro+', NULL),
  ('Frutas', 'Maracuyá', NULL, 'Agro+', NULL),
  ('Frutas', 'Mora', NULL, 'Agro+', NULL),
  ('Frutas', 'Naranjilla', NULL, 'Agro+', NULL),
  ('Frutas', 'Papaya', NULL, 'Agro+', NULL),
  ('Frutas', 'Piña', NULL, 'Agro+', NULL),
  ('Frutas', 'Pitahaya', NULL, 'Agro+', NULL),
  ('Frutas', 'Tomate de árbol', NULL, 'Agro+', NULL),
  ('Verduras', 'Acelga', NULL, 'Agro+', NULL),
  ('Verduras', 'Brócoli', NULL, 'Agro+', NULL),
  ('Verduras', 'Cebolla blanca', NULL, 'Agro+', NULL),
  ('Verduras', 'Cebolla paiteña', NULL, 'Agro+', NULL),
  ('Verduras', 'Cilantro', NULL, 'Agro+', NULL),
  ('Verduras', 'Lechuga', NULL, 'Agro+', NULL),
  ('Verduras', 'Pimiento', NULL, 'Agro+', NULL),
  ('Verduras', 'Tomate riñón', NULL, 'Agro+', NULL),
  ('Verduras', 'Zanahoria', NULL, 'Agro+', NULL),
  ('Legumbres', 'Arveja', NULL, 'Agro+', NULL),
  ('Legumbres', 'Chocho', NULL, 'Agro+', NULL),
  ('Legumbres', 'Fréjol', NULL, 'Agro+', NULL),
  ('Legumbres', 'Haba', NULL, 'Agro+', NULL),
  ('Granos', 'Arroz', NULL, 'Agro+', NULL),
  ('Granos', 'Cebada', NULL, 'Agro+', NULL),
  ('Granos', 'Choclo', NULL, 'Agro+', NULL),
  ('Granos', 'Maíz', NULL, 'Agro+', NULL),
  ('Granos', 'Quinua', NULL, 'Agro+', NULL),
  ('Café y cacao', 'Cacao', NULL, 'Agro+', NULL),
  ('Café y cacao', 'Café', NULL, 'Agro+', NULL),
  ('Frutas', 'Aguacate Fuerte', 'Fuerte', 'MAG/SIPA', 'Aguacate Fuerte'),
  ('Frutas', 'Badea', NULL, 'MAG/SIPA', 'Badea'),
  ('Frutas', 'Coco', NULL, 'MAG/SIPA', 'Coco Seco'),
  ('Frutas', 'Coco Manila', 'Manila', 'MAG/SIPA', 'Coco Manila'),
  ('Frutas', 'Frutilla', NULL, 'MAG/SIPA', 'Frutilla'),
  ('Frutas', 'Limón Sutil', 'Sutil', 'MAG/SIPA', 'Limón Sutil'),
  ('Frutas', 'Mango de chupar', NULL, 'MAG/SIPA', 'Mango de Chupar'),
  ('Frutas', 'Melón', NULL, 'MAG/SIPA', 'Melón'),
  ('Frutas', 'Mora de Castilla', NULL, 'MAG/SIPA', 'Mora de Castilla'),
  ('Frutas', 'Naranja', NULL, 'MAG/SIPA', 'Naranja'),
  ('Frutas', 'Naranjilla Híbrida', NULL, 'MAG/SIPA', 'Naranjilla Híbrida'),
  ('Frutas', 'Naranjilla Roja Palora', 'Roja Palora', 'MAG/SIPA', 'Naranjilla Roja Palora'),
  ('Frutas', 'Papaya Camila', 'Camila', 'MAG/SIPA', 'Papaya Camila'),
  ('Frutas', 'Papaya Hawaiana', 'Hawaiana', 'MAG/SIPA', 'Papaya Hawaiana'),
  ('Frutas', 'Plátano', NULL, 'MAG/SIPA', 'Plátano Barraganete Maduro'),
  ('Frutas', 'Plátano Barraganete', 'Barraganete', 'MAG/SIPA', 'Plátano Barraganete Verde'),
  ('Frutas', 'Plátano Dominico', 'Dominico', 'MAG/SIPA', 'Plátano Dominico Verde'),
  ('Frutas', 'Sandía', NULL, 'MAG/SIPA', 'Sandía Nacional'),
  ('Verduras', 'Ajo', NULL, 'MAG/SIPA', 'Ajo Bulbo Seco'),
  ('Verduras', 'Cebolla perla', NULL, 'MAG/SIPA', 'Cebolla Perla Nacional Seca'),
  ('Verduras', 'Col', NULL, 'MAG/SIPA', 'Col'),
  ('Verduras', 'Pepino', NULL, 'MAG/SIPA', 'Pepinillo Pepino'),
  ('Verduras', 'Remolacha', NULL, 'MAG/SIPA', 'Remolacha'),
  ('Verduras', 'Zapallo', NULL, 'MAG/SIPA', 'Zapallo'),
  ('Legumbres', 'Arveja Quantum', 'Quantum', 'MAG/SIPA', 'Arveja Tierna en Vaina-Quantum'),
  ('Legumbres', 'Arveja Semiverde', 'Semiverde', 'MAG/SIPA', 'Arveja Tierna en Vaina-Semiverde'),
  ('Legumbres', 'Fréjol Blanco Leche', 'Blanco Leche', 'MAG/SIPA', 'Fréjol Tierno en Vaina Blanco Leche'),
  ('Legumbres', 'Fréjol Canario', 'Canario', 'MAG/SIPA', 'Fréjol Tierno en Vaina Canario'),
  ('Legumbres', 'Fréjol Cargabello', 'Cargabello', 'MAG/SIPA', 'Fréjol Tierno en Vaina Cargabello'),
  ('Legumbres', 'Fréjol Centenario', 'Centenario', 'MAG/SIPA', 'Frejol tierno en Vaina Centenario'),
  ('Legumbres', 'Fréjol Gema', 'Gema', 'MAG/SIPA', 'Fréjol en Vaina - Gema'),
  ('Legumbres', 'Fréjol Paragache', 'Paragache', 'MAG/SIPA', 'Fréjol Tierno en Vaina Paragache'),
  ('Tubérculos', 'Papa Bolona', 'Bolona', 'MAG/SIPA', 'Papa Bolona'),
  ('Tubérculos', 'Papa Capiro', 'Capiro', 'MAG/SIPA', 'Papa Capiro'),
  ('Tubérculos', 'Papa Chaucha', 'Chaucha', 'MAG/SIPA', 'Papa Chaucha'),
  ('Tubérculos', 'Papa Diamante', 'Diamante', 'MAG/SIPA', 'Papa Diamante'),
  ('Tubérculos', 'Papa Esperanza', 'Esperanza', 'MAG/SIPA', 'Papa Esperanza'),
  ('Tubérculos', 'Papa Fripapa', 'Fripapa', 'MAG/SIPA', 'Papa Fripapa'),
  ('Tubérculos', 'Papa Gabriela', 'Gabriela', 'MAG/SIPA', 'Papa Gabriela'),
  ('Tubérculos', 'Papa Leona Negra', 'Leona Negra', 'MAG/SIPA', 'Papa Leona Negra'),
  ('Tubérculos', 'Papa Puzda', 'Puzda', 'MAG/SIPA', 'Papa Puzda'),
  ('Tubérculos', 'Papa Rosita', 'Rosita', 'MAG/SIPA', 'Papa Rosita'),
  ('Tubérculos', 'Papa Santa Catalina', 'Santa Catalina', 'MAG/SIPA', 'Papa Santa Catalina'),
  ('Tubérculos', 'Papa Suprema', 'Suprema', 'MAG/SIPA', 'Papa suprema'),
  ('Tubérculos', 'Papa Única', 'Única', 'MAG/SIPA', 'Papa Única')
)
INSERT INTO public.productos_referencia
  (nombre, id_categoria, variedad, fuente, fuente_url, nombre_en_fuente, estado)
SELECT i.nombre, c.id_categoria, i.variedad, i.fuente,
       CASE WHEN i.fuente = 'MAG/SIPA' THEN 'https://www.datosabiertos.gob.ec/dataset/precios-monitoreado-de-productos-en-mercados-mayoristas-a-nivel-nacional' END,
       i.nombre_en_fuente, 'aprobado'
FROM inventario AS i
JOIN public.categorias_agricolas AS c ON c.nombre_categoria = i.categoria;

WITH alias (producto, nombre, fuente, nombre_en_fuente) AS (
  VALUES
  ('Papa', 'patata', 'Agro+', NULL),
  ('Papa', 'papas', 'Agro+', NULL),
  ('Papa Superchola', 'superchola', 'Agro+', NULL),
  ('Melloco', 'ulluco', 'Agro+', NULL),
  ('Yuca', 'mandioca', 'Agro+', NULL),
  ('Camote', 'batata', 'Agro+', NULL),
  ('Aguacate', 'palta', 'Agro+', NULL),
  ('Aguacate Hass', 'palta hass', 'Agro+', NULL),
  ('Banano', 'guineo', 'Agro+', NULL),
  ('Banano', 'banana', 'Agro+', NULL),
  ('Maracuyá', 'fruta de la pasión', 'Agro+', NULL),
  ('Naranjilla', 'lulo', 'Agro+', NULL),
  ('Piña', 'ananá', 'Agro+', NULL),
  ('Pitahaya', 'pitaya', 'Agro+', NULL),
  ('Pitahaya', 'fruta del dragón', 'Agro+', NULL),
  ('Tomate de árbol', 'tamarillo', 'Agro+', NULL),
  ('Cebolla blanca', 'cebolla larga', 'Agro+', NULL),
  ('Cebolla paiteña', 'cebolla roja', 'Agro+', NULL),
  ('Cilantro', 'culantro', 'Agro+', NULL),
  ('Tomate riñón', 'tomate común', 'Agro+', NULL),
  ('Arveja', 'guisante', 'Agro+', NULL),
  ('Chocho', 'tarwi', 'Agro+', NULL),
  ('Chocho', 'altramuz', 'Agro+', NULL),
  ('Fréjol', 'frijol', 'Agro+', NULL),
  ('Fréjol', 'judía', 'Agro+', NULL),
  ('Fréjol', 'poroto', 'Agro+', NULL),
  ('Choclo', 'maíz tierno', 'Agro+', NULL),
  ('Choclo', 'elote', 'Agro+', NULL),
  ('Quinua', 'quinoa', 'Agro+', NULL),
  ('Papa Superchola', 'Papa Súper Chola', 'MAG/SIPA', 'Papa Súper Chola'),
  ('Arveja', 'Arveja Tierna en Vaina', 'MAG/SIPA', 'Arveja Tierna en Vaina'),
  ('Haba', 'Haba Tierna en Vaina', 'MAG/SIPA', 'Haba Tierna en Vaina'),
  ('Cebolla blanca', 'Cebolla Blanca en Rama', 'MAG/SIPA', 'Cebolla Blanca en Rama'),
  ('Choclo', 'Maíz Suave Choclo', 'MAG/SIPA', 'Maíz Suave Choclo'),
  ('Zanahoria', 'Zanahoria Amarilla', 'MAG/SIPA', 'Zanahoria Amarilla'),
  ('Pepino', 'Pepinillo Pepino', 'MAG/SIPA', 'Pepinillo Pepino')
)
INSERT INTO public.alias_producto_referencia
  (id_producto_referencia, nombre, fuente, fuente_url, nombre_en_fuente)
SELECT p.id, a.nombre, a.fuente,
       CASE WHEN a.fuente = 'MAG/SIPA' THEN 'https://www.datosabiertos.gob.ec/dataset/precios-monitoreado-de-productos-en-mercados-mayoristas-a-nivel-nacional' END,
       a.nombre_en_fuente
FROM alias AS a
JOIN public.productos_referencia AS p ON p.nombre = a.producto;

COMMIT;
