{
  staticDest = name: target: let
    dest =
      if builtins.isString target
      then target
      else target.dest;
    # glibc POSIX ERE rejects escaped braces
    expanded = builtins.match "[$][{][^}]*:-[$]HOME/([^}]+)[}](.*)" dest;
    plain = builtins.match "[$]HOME/(.*)" dest;
    braced = builtins.match "[$][{]HOME[}]/(.*)" dest;
  in
    if expanded != null
    then (builtins.elemAt expanded 0) + (builtins.elemAt expanded 1)
    else if plain != null
    then builtins.elemAt plain 0
    else if braced != null
    then builtins.elemAt braced 0
    else throw "agent-skills: cannot derive a static destination for target '${name}' from '${dest}'";
}
