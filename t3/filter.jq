# What of a T3 Code settings file goes into the repo: $held is the repo's copy, $own what the machine's
# profile sets for itself, which stays there. Only the keys the repo's copy already has, over its own values.
$held[0] as $old
| $old + with_entries(select(.key as $k | ($old | has($k)) and ($own | has($k) | not)))
