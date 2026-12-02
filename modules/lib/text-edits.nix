let
  splitOnce = needle: text: let
    needleLength = builtins.stringLength needle;
    textLength = builtins.stringLength text;
    offsets = builtins.filter (offset: builtins.substring offset needleLength text == needle) (
      builtins.genList (offset: offset) (
        if textLength < needleLength
        then 0
        else textLength - needleLength + 1
      )
    );
  in
    if offsets == []
    then null
    else let
      offset = builtins.head offsets;
    in {
      before = builtins.substring 0 offset text;
      after = builtins.substring (offset + needleLength) (textLength - offset - needleLength) text;
    };
in {
  applyEdits = edits: original:
    builtins.foldl' (text: edit: let
      from = splitOnce edit.from text;
    in
      if from == null
      then throw "text-edits: missing edit anchor '${edit.from}'"
      else if edit ? until
      then let
        until = splitOnce edit.until from.after;
      in
        if until == null
        then throw "text-edits: missing edit anchor '${edit.until}' after '${edit.from}'"
        else from.before + edit.until + until.after
      else builtins.replaceStrings [edit.from] [edit.to] text)
    original
    edits;
}
