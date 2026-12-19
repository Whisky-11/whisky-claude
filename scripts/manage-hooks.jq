# Only exact commands generated for Whisky Claude's private helper are owned.
def command($path; $event): (($path | @sh) + " " + $event);
def owns:
  . as $h | ($h.type? == "command" and
     any(["done","attention","working","thinking"][];
         $h.command? == command($helper; .)));
def strip_ours:
  map(if (.hooks? | type) == "array" and any(.hooks[]; owns)
      then (.hooks |= map(select(owns | not))) | select(.hooks | length > 0)
      else . end);
def legacy_covers($arg; $matcher):
  any(.[]; (.matcher // "") == ($matcher // "") and
      any((.hooks // [])[]; .type? == "command" and
          (.command? == command($legacy; $arg) or .command? == ($legacy + " " + $arg))));
def wire($event; $arg; $matcher):
  (.[$event] // []) as $groups
  | if ($groups | type) != "array" then error("hook event must be an array: " + $event)
    elif ($groups | legacy_covers($arg; $matcher)) then .
    else .[$event] = ($groups + [
      (if $matcher == null then {} else {matcher: $matcher} end)
      + {hooks: [{type: "command", command: command($helper; $arg), async: true}]}
    ]) end;
if type != "object" or ((.hooks // {}) | type) != "object" then
  error("settings must be an object with an optional hooks object")
else
  .hooks |= ((. // {}) | with_entries(
    if (.value | type) == "array" and any(.value[]; (.hooks? | type) == "array" and any(.hooks[]; owns))
    then (.value |= strip_ours) | select(.value | length > 0)
    else . end))
  | if $mode == "install" then
      .hooks |= (wire("Stop"; "done"; null)
        | wire("Notification"; "attention"; "permission_prompt|idle_prompt")
        | wire("PreToolUse"; "working"; null)
        | wire("UserPromptSubmit"; "thinking"; null))
    elif .hooks == {} then del(.hooks)
    else . end
end
