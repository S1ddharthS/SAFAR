// @vitest-environment jsdom
import { JourneyTools, distance } from "./JourneyTools";
import { EditPlan } from "./EditPlan";

import { beforeEach, afterEach, expect, test, vi } from "vitest";
import { render, screen, cleanup, waitFor, fireEvent, within } from "@testing-library/react";
import { Cover, TripPreview } from "./Pictures";
import userEvent from "@testing-library/user-event";
import { MemoryRouter } from "react-router-dom";
import { QueryClientProvider } from "@tanstack/react-query";
import { client, http, endDate, Notice } from "./core";
import Planner from "./Planner";
import Journey from "./Journey";
import { Checklist, Expenses } from "./Organise";
import { Today } from "./Today";
import { Home } from "./Home";
import { type ReactNode } from "react";
const me = { id: "a", name: "Test", interests: ["nature"] };
const t = {
  id: "1",
  members: [me, { id: "b", name: "Friend" }],
  my_role: "owner",
};
const plan = {
  title: "Kerala by boat",
  destination: "Kerala",
  days: [
    { day: 1, items: [] },
    { day: 2, items: [] },
  ],
};
const stops = [
  {
    name: "Cafe",
    index: 0,
    journey_version: "v1",
    my_status: "reached",
    people: [],
    checklist: [],
  },
  {
    name: "Museum",
    index: 1,
    people: [],
    checklist: [],
    image: "/museum.jpg",
    image_credit: "City museum",
    photos: ["/uploads/visit.jpg"],
  },
];
const responses: Record<string, unknown> = {
  "/trips/1/photos": [
    {
      id: "one",
      url: "/uploads/original.jpg",
      thumb_url: "/uploads/thumb.jpg",
      caption: "Our stop",
    },
  ],
  "/me": me,
  "/ai/plan": { plan },
  "/trips": t,
  "/trips/1/expenses": { categories: ["food"], items: [] },
  "/trips/1/expenses/balances": {
    total: 0,
    my_share: 0,
    by_category: {},
    transfers: [],
  },
  "/trips/1/checklist": [],
  "/trips/1/live": {
    day: { day: 1 },
    status: "live",
    group_done: 0,
    travellers: [
      { id: "me", is_me: true },
      {
        id: "p",
        name: "Priya",
        status: "reached",
        place: "Cafe",
        stale: true,
        minutes_ago: 21,
      },
    ],
    total_days: 1,
    progress: { done: 0, total: 2 },
    stops,
  },
  "/trips/1/stops/1/0/leave": { stops, next_index: 1 },
  "/trips/1/route?day=1&from_index=0&to_index=1": {
    modes: [{ label: "Bus", minutes: 75, cost: 15 }],
    on_the_way: [],
  },
  "/trips/1/stops/1/1/go": {},
};
const sent = vi.fn();
beforeEach(() => {
  localStorage.clear();
  vi.stubGlobal("scrollTo", vi.fn());
  HTMLDialogElement.prototype.showModal = function () {
    this.open = true;
  };
  HTMLDialogElement.prototype.close = function () {
    this.open = false;
  };
  http.defaults.adapter = async (config) => {
    const url = config.url!;
    if (config.method === "post") sent(url, config.data && JSON.parse(config.data));
    if (!(url in responses)) throw new Error("Missing fixture " + url);
    return {
      config,
      data: responses[url],
      headers: {},
      status: 200,
      statusText: "OK",
    };
  };
});
afterEach(() => {
  cleanup();
  client.clear();
  sent.mockClear();
  vi.unstubAllGlobals();
});
function mount(ui: ReactNode) {
  render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={["/plan?q=Kerala&date=2028-02-28&days=2"]}>
        {ui}
        <Notice />
      </MemoryRouter>
    </QueryClientProvider>,
  );
  return userEvent.setup();
}
test("calendar dates include the first travel day", () => {
  expect(endDate("2028-02-28", 2)).toBe("2028-02-29");
  expect(endDate("2027-12-31", 2)).toBe("2028-01-01");
  expect(endDate("", 3)).toBeNull();
});
test("preview links to each day and opens full uploaded photos", async () => {
  const user = mount(
    <TripPreview
      t={{
        ...t,
        photo_count: 1,
        plan: {
          days: [{ day: 2, title: "Fort", base: "Kochi", image: "/fort.jpg" }],
        },
      }}
    />,
  );
  expect(screen.getByText("Fort").closest("a")?.getAttribute("href")).toBe("/trips/1/plan?day=2");
  expect(screen.getByAltText("Kochi").getAttribute("src")).toBe("/fort.jpg");
  await user.click(await screen.findByAltText("Our stop"));
  expect(within(screen.getByRole("dialog")).getByRole("img").getAttribute("src")).toBe(
    "/uploads/original.jpg",
  );
});
test("a broken cover falls back to the actual itinerary with its own credit", () => {
  mount(
    <Cover
      trip={{
        destination: "Mumbai",
        cover_url: "/expired",
        cover_credit: "Wrong credit",
        plan: {
          days: [
            {
              items: [
                {
                  name: "Gateway",
                  image: "/gateway.jpg",
                  image_credit: "Gateway photographer",
                },
              ],
            },
          ],
        },
      }}
    />,
  );
  fireEvent.error(screen.getByAltText("Mumbai"));
  expect(screen.getByAltText("Gateway").getAttribute("src")).toBe("/gateway.jpg");
  expect(screen.queryByText("Wrong credit")).toBeNull();
  expect(screen.getByText("Gateway photographer")).toBeTruthy();
});
test("unknown destinations do not display an unrelated Kashmir photo", () => {
  mount(<Cover trip={{ destination: "Mumbai" }} />);
  expect(screen.queryByRole("img")).toBeNull();
});
test("live stops and the next-place dialog both include pictures", async () => {
  const user = mount(<Journey t={t} />);
  expect((await screen.findByAltText("Museum · Photo 1")).getAttribute("src")).toBe("/uploads/visit.jpg");
  await user.click(screen.getByText("Leaving →"));
  expect(
    within(await screen.findByRole("dialog"))
      .getByAltText("Museum")
      .getAttribute("src"),
  ).toBe("/museum.jpg");
});
test("destination bookmarks persist and can be removed", async () => {
  const user = mount(<Home />);
  await user.click(screen.getByLabelText("Save Goa"));
  expect(JSON.parse(localStorage.safarSaved)).toEqual(["Goa"]);
  await user.click(screen.getByLabelText("Save Goa"));
  expect(JSON.parse(localStorage.safarSaved)).toEqual([]);
});
test("planner saves the generated itinerary and dates", async () => {
  const user = mount(<Planner />);
  await screen.findByDisplayValue("nature");
  await user.click(screen.getByText("Generate itinerary"));
  await user.click(await screen.findByText("Save trip"));
  await waitFor(() =>
    expect(sent).toHaveBeenCalledWith(
      "/trips",
      expect.objectContaining({
        plan,
        start_date: "2028-02-28",
        end_date: "2028-02-29",
        is_public: false,
      }),
    ),
  );
});
test("expense splits reflect the selected members", async () => {
  const user = mount(<Expenses t={t} />);
  await user.type(await screen.findByPlaceholderText("Lunch"), "Bus");
  await user.type(screen.getByLabelText("Amount (₹)"), "210");
  await user.click(screen.getByLabelText("Friend"));
  await user.click(screen.getByText("Add expense"));
  await waitFor(() =>
    expect(sent).toHaveBeenCalledWith(
      "/trips/1/expenses",
      expect.objectContaining({
        amount: 210,
        paid_by: "a",
        split_between: ["a"],
      }),
    ),
  );
});
test("assigned checklist item is posted", async () => {
  const user = mount(<Checklist t={t} />);
  await user.type(screen.getByPlaceholderText("Add a task"), "Carry ID");
  await user.selectOptions(screen.getByLabelText("Assignee"), "b");
  await user.click(screen.getByText("Add"));
  await waitFor(() =>
    expect(sent).toHaveBeenCalledWith("/trips/1/checklist", {
      text: "Carry ID",
      category: "packing",
      assignee_id: "b",
    }),
  );
});
test("leaving opens route options and heading out targets the next stop", async () => {
  const user = mount(<Journey t={t} />);
  await user.click(await screen.findByText("Group check-ins (2)"));
  expect(screen.getByText(/Last update: Arrived at Cafe/)).toBeTruthy();
  await user.click(await screen.findByText("Leaving →"));
  await waitFor(() =>
    expect(sent).toHaveBeenCalledWith("/trips/1/stops/1/0/leave", {
      journey_version: "v1",
    }),
  );
  await screen.findByText(/Bus · 75 min/);
  await user.click(screen.getByText("I'm going"));
  await waitFor(() => expect(sent).toHaveBeenCalledWith("/trips/1/stops/1/1/go", undefined));
});

test("followers see host updates without movement controls and can split off", async () => {
  const url = "/trips/1/live";
  const original = responses[url] as object;
  responses[url] = { ...original, host_name: "Priya", following: true, together_count: 2, is_owner: false };
  responses[url + "/1/mode/independent"] = {};
  try {
    const user = mount(<Journey t={t} />);
    await screen.findByText("Following Priya");
    expect(screen.queryByText(/^Leaving/)).toBeNull();
    expect(screen.queryByText("I've reached")).toBeNull();
    await user.click(screen.getByText("Travel separately"));
    await waitFor(() => expect(sent).toHaveBeenCalledWith(url + "/1/mode/independent", undefined));
  } finally {
    responses[url] = original;
  }
});

test("live home shows the current place, meetup and next stop", async () => {
  responses["/trips/1/dashboard"] = {
    status: "live",
    day: { day: 1 },
    stops,
    current_index: 0,
    next_index: 1,
    together_count: 3,
    progress: { done: 0, total: 2 },
    currency: "INR",
    spent: 120,
    alerts: [],
    meetup: "Gate B",
  };
  mount(<Today trip={{ ...t, title: "Trip", status: "live" }} compact />);
  expect(await screen.findByText("Meet at Gate B")).toBeTruthy();
  expect(screen.getByText(/Next · Museum/)).toBeTruthy();
  expect(screen.getByText("Cafe")).toBeTruthy();
});

test("review multiple stops without changing the original plan", async () => {
  const original = {
    days: [1, 2].map((day) => ({
      day,
      items: [
        { name: "Cafe", time: "09:00", duration_min: 30, est_cost: 10, area: "City", lat: 12, lon: 76 },
      ],
    })),
  };
  let updated: any;
  const user = mount(<EditPlan plan={original} preview={(p) => (updated = p)} />);
  await user.click(screen.getByText("Edit plan"));
  const names = screen.getAllByLabelText("Place or activity");
  fireEvent.change(names[0], { target: { value: "Beach" } });
  fireEvent.change(names[1], { target: { value: "Museum" } });
  await user.click(screen.getByText("Review changes"));
  await user.click(await screen.findByText("Update preview"));
  await waitFor(() => expect(updated.days[1].items[0].name).toBe("Museum"));
  expect(updated.days[0].items[0].lat).toBeNull();
  expect(original.days[0].items[0].name).toBe("Cafe");
});

test("completed trips have no edit button", () => {
  mount(<EditPlan plan={plan} trip={{ ...t, status: "ended" }} />);
  expect(screen.queryByText("Edit plan")).toBeNull();
});

test("demo arrival and traffic never post a real check-in", async () => {
  const d = { day: { day: 1 }, today_day: 1, stops, next_index: 1, current_index: null, is_owner: true };
  responses["/trips/1/days/1/traffic"] = { applied: false, message: "Demo only", changes: [] };
  const user = mount(<JourneyTools b="/trips/1" d={d} busy={false} />);
  await user.click(screen.getByText(/GPS & traffic/));
  await user.click(screen.getByText("Demo arrival"));
  expect(screen.getByText(/Arrival detected at Museum/)).toBeTruthy();
  expect(sent).not.toHaveBeenCalled();
  await user.click(screen.getByText("Demo delay +20 min"));
  await screen.findByText("Demo only");
  expect(sent).toHaveBeenCalledWith("/trips/1/days/1/traffic", { index: 1, demo: true });
  expect(distance(10, 76, { lat: 10.0005, lon: 76 })).toBeLessThan(100);
});
