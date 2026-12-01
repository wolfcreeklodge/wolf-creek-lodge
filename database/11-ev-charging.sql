-- ==========================================================================
-- 11-ev-charging.sql
-- A NEMA 14-50 outlet (240V, Level 2) for EV charging, installed November
-- 2026. Usable by guests of all three SKUs, free; guests bring their own
-- mobile connector (no cable is left at the outlet).
--
-- Adds one amenity string (kept in the lists' alphabetical order) and one
-- highlight card to every property. The site, the JSON-LD amenityFeature,
-- /llms.txt and the MCP server all read these columns, so this is the one
-- place the fact needs to change.
--
-- Idempotent: re-running adds nothing twice. Apply with
--   docker exec -i wcl-database psql -U wolfcreek -d wolfcreek < database\11-ev-charging.sql
-- ==========================================================================

BEGIN;

UPDATE properties
   SET amenities = (
         SELECT jsonb_agg(a ORDER BY lower(a))
           FROM (SELECT jsonb_array_elements_text(amenities) AS a
                 UNION
                 SELECT 'EV charging (NEMA 14-50 outlet, bring your cable)') s
       ),
       updated_at = now()
 WHERE NOT amenities ? 'EV charging (NEMA 14-50 outlet, bring your cable)';

UPDATE properties
   SET highlights = coalesce(highlights, '[]'::jsonb) || jsonb_build_array(jsonb_build_object(
         'icon', 'ev',
         'title', 'EV charging',
         'description', 'A 240V NEMA 14-50 outlet by the parking, free for guests. Bring your car''s mobile connector.'
       )),
       updated_at = now()
 WHERE NOT coalesce(highlights, '[]'::jsonb) @> '[{"icon": "ev"}]';

COMMIT;
