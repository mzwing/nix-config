rec {
  host = "127.0.0.1";
  port = 3425;
  baseUrl = "http://${host}:${toString port}/v1";

  # Machines without a gateway of their own call this server's, through EdgeOne
  remote = "mzwing-azure";
  publicDomain = "ai.service.mzwing.eu.org";

  verify = {
    threshold = 0.7;
    # Matching provider prefixes also alert this Telegram group
    providerChats."qiqi-" = "-1003964696333";
    # Checking trusted providers would spend their quota
    excludeProviders = [
      "agy-cli"
      "awaae-newapi"
      "claude"
      "cline"
      "codearts"
      "codex"
      "copilot"
      "cupboard-misakacloud"
      "cursor"
      "deepseek"
      "devin"
      "dzmm"
      "kimi-code-cn"
      "lbyxiaolizi-opencode-zen"
      "modelscope"
      "nvidia-nim"
      "opencode-zen-free"
      "openrouter"
      "qiqi-kimi"
      "qiqi-nvidia-nim"
      "remote-magpie-cn"
      "remote-magpie-us"
      "rmqg-gemini"
      "rmqg-gpt"
      "siliconflow"
      "trae-cn"
      "trae-global"
      "typesafe"
      "wokey"
      "workbuddy"
      "workbuddy-ai"
      "zcode"
      "zed"
    ];
    excludeModels = [
      "gemini-*"
    ];
    aliases = {
      # lm-detector fingerprints GPT-6 Astra and GPT-6.1 Sol as one model
      "gpt-6.1-sol" = "gpt-6-astra";
      k3 = "kimi-k3";
    };
  };
}
