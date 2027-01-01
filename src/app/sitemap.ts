import type { MetadataRoute } from "next";
import { siteURL } from "@/lib/site";

export default function sitemap(): MetadataRoute.Sitemap {
  return [
    {
      url: siteURL.href,
      lastModified: new Date(),
      changeFrequency: "weekly",
      priority: 1,
    },
    {
      url: new URL("/macos", siteURL).href,
      changeFrequency: "monthly",
      priority: 0.7,
    },
  ];
}
