# Root subdir keeps skills/oh-my-webbridge/references -> ../../docs/content/docs inside safeSourceRoot
{
  pin = {
    type = "github";
    owner = "oh-my-webbridge";
    repo = "oh-my-webbridge";
    releasePrefix = "v";
  };

  filter.maxDepth = 0;
}
