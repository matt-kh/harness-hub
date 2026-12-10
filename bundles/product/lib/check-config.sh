#!/usr/bin/env bash
# Doctor check product-config (offline, read-only): validates the product.* config, read as one
# JSON object on stdin (the doctor command templates the configured values into a here-document):
#   {"prd_sections": [...], "categories": [...], "model": "...", "buckets": {...}}
#   prd_sections  product.prd_sections: a non-empty array of {id, heading, required?}; id is
#                 lower-case snake_case, unique and not requirements or sources (reserved),
#                 heading not blank, required a boolean
#   categories    product.release_notes.categories: an array of {label, heading}, label and
#                 heading not blank, labels unique (an empty array is valid: all under Other)
#   model         product.prioritisation.model: a known model (rice)
#   buckets       product.roadmap.buckets: exactly now, next and later, each an array of
#                 non-blank fixVersion / milestone names, no name in two buckets
# The first output line is the doctor's detail: on failure it names the key and the fix.
# Exit 0 valid, 1 a problem. bash 3.2, jq.
set -uo pipefail
json=$(cat)
if ! jq -e 'type == "object"' >/dev/null 2>&1 <<<"$json"; then
  echo "product config could not be read as one JSON object; check the [product] keys in harness.toml for stray quotes, then harness apply"
  exit 1
fi
errf=$(mktemp "${TMPDIR:-/tmp}/product-check.XXXXXX") || { echo "product config check could not create a temporary file; set TMPDIR to a writable directory and run harness doctor again"; exit 1; }
trap 'rm -f "$errf"' EXIT
# One problem per line, each "<key>: <what is wrong>; <fix>". jq's own errors go to $errf.
problems=$(jq -r '
  def known_models: ["rice"];
  def bad(k; msg): "\(k): \(msg)";
  def blank: (type != "string") or (test("\\S") | not);
  # a string field of table $e at key $k: missing, not a string, or blank -> one problem
  def text_field($e; $k; $f; $eg):
    if ($e | has($f)) | not then bad($k; "\($f) is missing; set \($f) = \($eg)")
    elif ($e[$f] | type) != "string" then bad($k; "\($f) is not a string (\($e[$f] | type)); set \($f) = \($eg)")
    elif $e[$f] | blank then bad($k; "\($f) is empty or blank; set \($f) = \($eg)")
    else empty end;
  def unknown_keys($e; $k; $allowed):
    [$e | keys[] | select(. as $x | $allowed | index([$x]) | not)] as $x
    | if ($x | length) > 0 then bad($k; "unknown key(s) \($x | join(", ")); keep only \($allowed | join(", "))") else empty end;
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
              (if ($e | has("id")) | not then bad($k; "id is missing; set id = \"problem\" style (lower-case snake_case)")
               elif ($e.id | type) != "string" then bad($k; "id is not a string (\($e.id | type)); set id = \"problem\" style")
               elif ($e.id | test("^[a-z][a-z0-9_]*$") | not) then bad($k; "id \($e.id | @json) is not lower-case snake_case; set id = \"non_goals\" style")
               elif (["requirements", "sources"] | index([$e.id])) then bad($k; "id \($e.id | @json) is reserved (/write-prd renders its own \($e.id) heading); choose another id")
               else empty end),
              text_field($e; $k; "heading"; "\"Problem\" style"),
              (if ($e | has("required")) and (($e.required | type) != "boolean")
               then bad($k; "required is not true or false; set required = true or false") else empty end),
              unknown_keys($e; $k; ["heading", "id", "required"])
            end),
        ([$s[] | objects | .id | strings] | group_by(.) | map(select(length > 1) | .[0])) as $dup
        | if ($dup | length) > 0 then bad("product.prd_sections"; "duplicate id(s) \($dup | join(", ")); give every section its own id") else empty end
      end
  ),
  (
    (.categories) as $c
    | if ($c | type) != "array" then bad("product.release_notes.categories"; "is not a list; write it as an array of { label, heading } tables, e.g. [{ label = \"bug\", heading = \"Fixed\" }]")
      else
        ($c | to_entries[]
          | .key as $i | .value as $e
          | "product.release_notes.categories[\($i)]" as $k
          | if ($e | type) != "object" then bad($k; "is not a table; write it as { label = \"bug\", heading = \"Fixed\" }")
            else
              text_field($e; $k; "label"; "\"bug\" style (an issue or MR/PR label)"),
              text_field($e; $k; "heading"; "\"Fixed\" style"),
              unknown_keys($e; $k; ["heading", "label"])
            end),
        ([$c[] | objects | .label | strings] | group_by(.) | map(select(length > 1) | .[0])) as $dup
        | if ($dup | length) > 0 then bad("product.release_notes.categories"; "duplicate label(s) \($dup | join(", ")); list every label once") else empty end
      end
  ),
  (
    (.model) as $m
    | if has("model") | not then bad("product.prioritisation.model"; "is not set; set it to one of \(known_models | join(", "))")
    elif (.model | type) != "string" then bad("product.prioritisation.model"; "is not a string (\(.model | type)); set it to one of \(known_models | join(", "))")
    elif any(known_models[]; . == $m) | not then bad("product.prioritisation.model"; "\(.model | @json) is not a known model; set it to one of \(known_models | join(", "))")
    else empty end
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
            | select((.value | type) != "array" or ([.value[] | select(blank)] | length) > 0)
            | bad("product.roadmap.buckets.\(.key)"; "is not a list of fixVersion / milestone names; write it as [\"1.4.0\"] or []")),
          ([$b | to_entries[] | select(.key == "now" or .key == "next" or .key == "later") | select(.value | type == "array")
            | .value | unique | .[] | strings] | group_by(.) | map(select(length > 1) | .[0])) as $dup
          | if ($dup | length) > 0 then bad("product.roadmap.buckets"; "version(s) \($dup | join(", ")) in more than one bucket; keep each in one of now, next or later") else empty end
      end
  )
' <<<"$json" 2>"$errf")
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "product config check failed in jq (exit $rc); run harness doctor again and report this line: $(head -1 "$errf")"
  exit 1
fi
if [ -n "$problems" ]; then
  printf '%s\n' "$problems"
  exit 1
fi
n=$(jq -r '.prd_sections | length' <<<"$json")
c=$(jq -r '.categories | length' <<<"$json")
v=$(jq -r '[.buckets[] | length] | add // 0' <<<"$json")
echo "product config valid: $n PRD section(s), $c release-note label(s), model $(jq -r '.model' <<<"$json"), $v roadmap version(s) in now/next/later"
exit 0
