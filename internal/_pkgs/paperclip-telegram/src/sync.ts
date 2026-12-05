import postgres from "postgres";
import manifest from "./manifest.js";

const packagePath = process.env.PAPERCLIP_TELEGRAM_PACKAGE_PATH ?? "/var/lib/paperclip/plugins/mzwing-telegram";

async function syncPluginRegistration(): Promise<void> {
  const sql = postgres({
    host: "/run/postgresql",
    database: "paperclip",
    max: 1,
  });

  try {
    const [tables] = await sql<{ reg: string | null }[]>`SELECT to_regclass('public.plugins') AS reg`;
    if (!tables?.reg) return;

    const categoriesJson = JSON.stringify(manifest.categories);
    const manifestJson = JSON.stringify(manifest);

    const [pluginRow] = await sql<{ id: string }[]>`
      INSERT INTO public.plugins (
        plugin_key,
        package_name,
        version,
        api_version,
        categories,
        manifest_json,
        status,
        install_order,
        package_path,
        last_error
      )
      VALUES (
        ${manifest.id},
        ${"paperclip-telegram"},
        ${manifest.version},
        ${manifest.apiVersion},
        ${categoriesJson}::jsonb,
        ${manifestJson}::jsonb,
        ${"ready"},
        (SELECT COALESCE(MAX(install_order), 0) + 1 FROM public.plugins),
        ${packagePath},
        NULL
      )
      ON CONFLICT (plugin_key) DO UPDATE SET
        package_name = EXCLUDED.package_name,
        version = EXCLUDED.version,
        api_version = EXCLUDED.api_version,
        categories = EXCLUDED.categories,
        manifest_json = EXCLUDED.manifest_json,
        status = 'ready',
        package_path = EXCLUDED.package_path,
        last_error = NULL,
        updated_at = now()
      RETURNING id
    `;

    if (!pluginRow) return;

    const companies = await sql<{ id: string }[]>`
      SELECT id FROM public.companies WHERE status <> 'archived'
    `;

    for (const company of companies) {
      await sql`
        INSERT INTO public.plugin_config (plugin_id, company_id, config_json, last_error)
        VALUES (${pluginRow.id}, ${company.id}, '{}'::jsonb, NULL)
        ON CONFLICT (plugin_id, company_id) DO UPDATE SET
          last_error = NULL,
          updated_at = now()
      `;
    }
  } finally {
    await sql.end({ timeout: 2 });
  }
}

await syncPluginRegistration();
