// A place's page — /v/<slug> (061, 062). What a shared link opens when the app isn't
// installed (with the app, bwdy.site/v/* opens there — see src/lib/appLinks.ts). Public:
// the middleware guards only /together,/split,/party, and venue_page() is anon-callable.
import type { Metadata } from "next";
import { VenuePageView } from "@/components/venue-page/VenuePageView";

export async function generateMetadata({ params }: { params: Promise<{ slug: string }> }): Promise<Metadata> {
  const { slug } = await params;
  const name = slug.replace(/-/g, " ").replace(/\b\w/g, (c) => c.toUpperCase());
  return { title: name, description: `Hours, offers and tables at ${name} on brewdiary.` };
}

export default async function VenuePageRoute({ params }: { params: Promise<{ slug: string }> }) {
  const { slug } = await params;
  return <VenuePageView slug={slug.toLowerCase()} />;
}
