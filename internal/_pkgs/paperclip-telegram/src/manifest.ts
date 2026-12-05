import type { PaperclipPluginManifestV1 } from "@paperclipai/plugin-sdk";

export const pluginKey = "mzwing.telegram";

const manifest: PaperclipPluginManifestV1 = {
  id: pluginKey,
  apiVersion: 1,
  version: "0.1.0",
  displayName: "Telegram Supergroup Bridge",
  description: "Routes Paperclip agents across companies into Telegram Forum Topics",
  author: "mzwing",
  categories: ["connector", "automation"],
  capabilities: [
    "companies.read",
    "issues.read",
    "issues.update",
    "issue.comments.read",
    "issue.comments.create",
    "issue.comments.create_human_attributed",
    "approvals.read",
    "approvals.respond",
    "agents.read",
    "agents.pause",
    "agents.resume",
    "agent.sessions.create",
    "agent.sessions.send",
    "agent.sessions.close",
    "access.members.read",
    "plugin.state.read",
    "plugin.state.write",
    "events.subscribe",
  ],
  entrypoints: {
    worker: "./dist/worker.js",
  },
  instanceConfigSchema: {
    type: "object",
    additionalProperties: true,
  },
};

export default manifest;
