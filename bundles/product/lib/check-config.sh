#!/usr/bin/env bash
# Doctor check product-config (offline, read-only): validates the product.* config, read as one
# JSON object on stdin (the doctor command templates the configured values into a here-document):
#   {"prd_sections": [...], "categories": {...}, "model": "...", "buckets": {...}}
#   prd_sections  product.prd_sections: a non-empty array of {id, heading, required?}; id is
#                 lower-case snake_case and unique, heading non-empty, required a boolean
#   categories    product.release_notes.categories: a table of label -> non-empty heading
#   model         product.prioritisation.model: a known model (rice)
#   buckets       product.roadmap.buckets: exactly now, next and later, each an array of
#                 non-empty fixVersion / milestone names
# The first output line is the doctor's detail: on failure it names the key and the fix.
# Exit 0 valid, 1 a problem. bash 3.2, jq.
set -uo pipefail
json=$(cat)
if ! jq -e 'type == "object"' >/dev/null 2>&1 <<<"$json"; then
  echo "product config could not be read as one JSON object; check the [product] keys in harness.toml for stray quotes, then harness apply"
  exit 1
fi
# One problem per line, each "<key>: <what is wrong>; <fix>".
problems=$(jq -r '
  def known_models: ["rice"];
  def bad(k; msg): "\(k): \(msg)";
  (
    (.prd_sections) as $s
    | if ($s | type) != "array" then bad("product.prd_sections"; "is not a list; write it as an array of { id, heading, required } tables")
      elif ($s | length) == 0 then bad("product.prd_sections"; "is empty; list at least one section, e.g. { id = \"problem\", heading = \"Problem\", required = true }")
      else
        ($s | to_entries[]
          | .key as $i | .value as $e
          | "product.prd_sections[\($i)]" as $k
          | if ($e | type) != "object" then bad($k; "is not a table; write it as { id = \"...\", heading = \"...\" }")
            else
              (if (($e.id // null) | type) != "string" or ($e.id | test("^[a-z][a-z0-9_]*$") | not)
               then bad($k; "id \(($e.id // "") | tostring | @json) is not lower-case snake_case; set id = \"non_goals\" style") else empty end),
              (if (($e.heading // null) | type) != "string" or $e.heading == ""
               then bad($k; "heading is missing or empty; set heading = \"Problem\" style") else empty end),
              (if ($e | has("required")) and (($e.required | type) != "boolean")
               then bad($k; "required is not true or false; set required = true or false") else empty end),
              ([$e | keys[] | select(. != "id" and . != "heading" and . != "required")] as $x
               | if ($x | length) > 0 then bad($k; "unknown key(s) \($x | join(", ")); keep only id, heading and required") else empty end)
            end),
        ([$s[] | objects | .id | strings] | group_by(.) | map(select(length > 1) | .[0])) as $dup
        | if ($dup | length) > 0 then bad("product.prd_sections"; "duplicate id(s) \($dup | join(", ")); give every section its own id") else empty end
      end
  ),
  (
    (.categories) as $c
    | if ($c | type) != "object" then bad("product.release_notes.categories"; "is not a table of label -> heading; write it as { enhancement = \"Added\", bug = \"Fixed\" }")
      else ($c | to_entries[] | select((.value | type) != "string" or .value == "")
            | bad("product.release_notes.categories.\(.key)"; "heading is not a non-empty string; set it to the section heading, e.g. \"Fixed\""))
      end
  ),
  (
    (.model) as $m
    | if any(known_models[]; . == $m) | not
      then bad("product.prioritisation.model"; "\($m | tostring | @json) is not a known model; set it to one of \(known_models | join(", "))") else empty end
  ),
  (
    (.buckets) as $b
    | if ($b | type) != "object" then bad("product.roadmap.buckets"; "is not a table; write it as { now = [], next = [], later = [] }")
      else
        (($b | keys) - ["now", "next", "later"]) as $extra
        | (["now", "next", "later"] - ($b | keys)) as $missing
        | (if ($extra | length) > 0 then bad("product.roadmap.buckets"; "unknown bucket(s) \($extra | join(", ")); use only now, next and later") else empty end),
          (if ($missing | length) > 0 then bad("product.roadmap.buckets"; "missing bucket(s) \($missing | join(", ")); set each of now, next and later (an empty list is fine)") else empty end),
          ($b | to_entries[] | select(.key == "now" or .key == "next" or .key == "later")
            | select((.value | type) != "array" or ([.value[] | select(type != "string" or . == "")] | length) > 0)
            | bad("product.roadmap.buckets.\(.key)"; "is not a list of fixVersion / milestone names; write it as [\"1.4.0\"] or []"))
      end
  )
' <<<"$json" 2>&1) || {
  echo "product config check failed in jq; run harness doctor again and report: $(printf '%s' "$problems" | head -1)"
  exit 1
}
if [ -n "$problems" ]; then
  printf '%s\n' "$problems"
  exit 1
fi
n=$(jq -r '.prd_sections | length' <<<"$json")
c=$(jq -r '.categories | length' <<<"$json")
v=$(jq -r '[.buckets[] | length] | add // 0' <<<"$json")
echo "product config valid: $n PRD section(s), $c release-note label(s), model $(jq -r '.model' <<<"$json"), $v roadmap version(s) in now/next/later"
exit 0
