// The website's twin of packages/brewdiary_core/lib/going_out.dart and offers.dart —
// the same cases as packages/brewdiary_core/test/going_out_test.dart and offers_test.dart.
import { describe, expect, it } from "vitest";
import {
  bookableDays,
  bookingDayWords,
  bookingSlots,
  clockWords,
  daysWords,
  fromVenueWall,
  hoursLine,
  offerDetails,
  offerFromJson,
  offerHeadline,
  parseHours,
  slotWords,
  venueOffsetMinutes,
  venuePageFromJson,
  venueWall,
  weekHours,
  weekdayShort,
  withinHours,
} from "@/lib/goingOut";

// Friday evening into Saturday, Sunday lunch; closed the rest. 2026-03-13 is a Friday.
const hours = parseHours({ "5": ["18:00", "01:00"], "7": ["12:00", "15:00"], "9": ["18:00", "23:00"], "3": ["25:00", "23:00"] });
const ist = (d: number, h: number, m = 0) => new Date(Date.UTC(2026, 2, d, h, m) - 330 * 60_000);

describe("hours and the place's clock", () => {
  it("keeps only well-formed days", () => {
    expect(Object.keys(hours).map(Number).sort()).toEqual([5, 7]);
    expect(hours[5]).toEqual({ open: 1080, close: 60 });
    expect(parseHours(null)).toEqual({});
  });

  it("India never moves; the UK and Europe keep summer time", () => {
    expect(venueOffsetMinutes("IN", new Date(Date.UTC(2026, 0, 1)))).toBe(330);
    expect(venueOffsetMinutes("GB", new Date(Date.UTC(2026, 0, 15)))).toBe(0);
    expect(venueOffsetMinutes("GB", new Date(Date.UTC(2026, 6, 15)))).toBe(60);
    expect(venueOffsetMinutes("DE", new Date(Date.UTC(2026, 6, 15)))).toBe(120);
    expect(venueOffsetMinutes("GB", new Date(Date.UTC(2026, 2, 29, 0, 59)))).toBe(0);
    expect(venueOffsetMinutes("GB", new Date(Date.UTC(2026, 2, 29, 1)))).toBe(60);
    expect(venueOffsetMinutes("FR", new Date(Date.UTC(2026, 9, 25, 0, 59)))).toBe(120);
    expect(venueOffsetMinutes("FR", new Date(Date.UTC(2026, 9, 25, 1)))).toBe(60);
    expect(venueOffsetMinutes("ZZ", new Date(Date.UTC(2026, 6, 15)))).toBe(0);
  });

  it("a wall-clock time at the place and back", () => {
    const at = fromVenueWall(new Date(Date.UTC(2026, 6, 10, 20, 30)), "GB");
    expect(at.toISOString()).toBe("2026-07-10T19:30:00.000Z");
    expect(venueWall(at, "GB").getUTCHours()).toBe(20);
  });

  it("open or not — the twin of within_hours()", () => {
    expect(withinHours(hours, ist(13, 19), "IN")).toBe(true);
    expect(withinHours(hours, ist(14, 0, 30), "IN")).toBe(true);
    expect(withinHours(hours, ist(14, 1), "IN")).toBe(false);
    expect(withinHours(hours, ist(13, 17, 59), "IN")).toBe(false);
    expect(withinHours(hours, ist(15, 14), "IN")).toBe(true);
    expect(withinHours(hours, ist(11, 20), "IN")).toBe(false);
    expect(withinHours({}, ist(11, 4), "IN")).toBe(true);
  });

  it("the words", () => {
    expect(clockWords(1080)).toBe("6 pm");
    expect(clockWords(1110)).toBe("6:30 pm");
    expect(clockWords(0)).toBe("midnight");
    expect(clockWords(720)).toBe("noon");
    expect(weekHours(hours).map((d) => `${weekdayShort(d.day)} ${d.words}`)).toEqual([
      "Mon closed", "Tue closed", "Wed closed", "Thu closed", "Fri 6 pm – 1 am", "Sat closed", "Sun noon – 3 pm",
    ]);
    expect(hoursLine(hours, ist(13, 19), "IN")).toBe("Open now · until 1 am");
    expect(hoursLine(hours, ist(13, 10), "IN")).toBe("Opens at 6 pm");
    expect(hoursLine(hours, ist(14, 2), "IN")).toBe("Closed now · opens tomorrow at noon");
    expect(hoursLine(hours, ist(11, 20), "IN")).toBe("Closed now · opens Friday at 6 pm");
    expect(hoursLine({}, ist(11, 20), "IN")).toBe("");
  });
});

describe("times to book", () => {
  it("the evening, past midnight, 15 minutes ahead at least", () => {
    const fri = new Date(Date.UTC(2026, 2, 13));
    const slots = bookingSlots(hours, fri, "IN", ist(13, 10));
    expect(slots[0].getTime()).toBe(ist(13, 18).getTime());
    expect(slots[slots.length - 1].getTime()).toBe(ist(14, 0, 30).getTime());
    expect(slots).toHaveLength(14);
    expect(bookingSlots(hours, fri, "IN", ist(13, 19, 10))[0].getTime()).toBe(ist(13, 19, 30).getTime());
    expect(bookingSlots(hours, new Date(Date.UTC(2026, 2, 11)), "IN", ist(10, 10))).toEqual([]);
    expect(slotWords(slots[0], "IN")).toBe("6 pm");
  });

  it("days skip the closed ones", () => {
    const days = bookableDays(hours, "IN", ist(13, 10), 4);
    expect(days.map((d) => ((d.getUTCDay() + 6) % 7) + 1)).toEqual([5, 7, 5, 7]);
    expect(bookingDayWords(days[0], "IN", ist(13, 10))).toBe("Today");
    expect(bookingDayWords(days[1], "IN", ist(13, 10))).toBe("Sun 15 Mar");
  });
});

describe("offers (062)", () => {
  const happy = offerFromJson({ title: "Happy hours", kind: "discount", value_type: "percent", value: 20, max_amount: 500, days: [1, 2, 3, 4], from_time: "18:00", to_time: "20:00" });
  const back = offerFromJson({ title: "10% back", kind: "cashback", value: 10, credit_days: 30 });
  const flat = offerFromJson({ title: "₹300 off", kind: "discount", value_type: "flat", value: 300, min_bill: 1500, applies_to: "food_soft" });

  it("the same words as the apps", () => {
    expect(offerHeadline(happy, "INR")).toBe("20% off");
    expect(offerHeadline(back, "INR")).toBe("10% back as credit");
    expect(offerHeadline(flat, "INR")).toBe("₹300 off");
    expect(offerDetails(happy, "INR")).toBe("up to ₹500 · Mon–Thu, 6 pm – 8 pm");
    expect(offerDetails(back, "INR")).toBe("every day · spend within 30 days");
    expect(offerDetails(flat, "INR")).toBe("on bills over ₹1,500 · food and soft drinks · every day");
    expect(offerDetails(happy, "INR", false)).toContain("food and soft drinks");
  });

  it("days in words", () => {
    expect(daysWords([])).toBe("every day");
    expect(daysWords([1, 2, 3, 4, 5])).toBe("weekdays");
    expect(daysWords([6, 7])).toBe("weekends");
    expect(daysWords([2, 3, 4])).toBe("Tue–Thu");
    expect(daysWords([1, 3, 5])).toBe("Mon, Wed, Fri");
  });

  it("a page keeps only the fixed highlights and reads its offers", () => {
    const p = venuePageFromJson({
      name: "Terrace 9", slug: "terrace-9", kind: "restaurant", country: "IN", highlights: ["rooftop", "free_shots"],
      offers: [{ title: "Happy hours", kind: "discount", value: 20, live_now: true }], offers_cover_alcohol: false, about: "  ",
    });
    expect(p.highlights).toEqual(["rooftop"]);
    expect(p.offers[0].liveNow).toBe(true);
    expect(p.offersCoverAlcohol).toBe(false);
    expect(p.about).toBeNull();
  });
});
