import type { MetadataRoute } from "next";
import { siteURL } from "@/lib/site";

export default function robots(): MetadataRoute.Robots {
  return {
    rules: [
      {
        userAgent: "*",
        allow: "/",
        disallow: ["/dashboard/", "/api/"],
      },
    ],
    sitemap: new URL("/sitemap.xml", siteURL).href,
  };
}
