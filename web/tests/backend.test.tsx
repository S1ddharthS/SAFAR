// @vitest-environment jsdom
import { beforeAll, afterEach, expect, test } from "vitest";
import { existsSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { render, cleanup, screen } from "@testing-library/react";
import { Route, Routes, MemoryRouter } from "react-router-dom";
import { QueryClientProvider } from "@tanstack/react-query";
import { http, client, type Data } from "../src/core";
import Trip from "../src/Trip";
const python =
  process.platform === "win32" ? "../backend/.venv/Scripts/python.exe" : "../backend/.venv/bin/python";
let b: string;
let data: Data;
beforeAll(() => {
  if (!existsSync(python)) return;
  const fixture = JSON.parse(
    execFileSync(python, ["tests/fixtures.py"], { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }),
  );
  b = fixture.base;
  data = fixture.data;
  http.defaults.adapter = async (config) => {
    const path = config.url!;
    if (config.method === "post" && path.endsWith("/messages/read"))
      return { data: { unread: 0 }, status: 200, statusText: "OK", headers: {}, config };
    if (!(path in data)) throw new Error("Missing response for " + path);
    return { data: data[path], status: 200, statusText: "OK", headers: {}, config };
  };
}, 60000);
afterEach(() => {
  cleanup();
  client.clear();
});
for (const [tab, content] of Object.entries({
  expenses: "Bus · ₹210",
  checklist: "Carry ID",
  chat: "Ready for the trip",
  live: "Live journey",
  people: "Travellers",
  photos: "Shared photos",
  albums: "AI albums",
  settings: "Trip settings",
  safety: "Safety centre",
  assistant: "AI travel assistant",
  changes: "Plan changes",
})) {
  test.skipIf(!existsSync(python))("FastAPI trip view /" + tab, async () => {
    render(
      <QueryClientProvider client={client}>
        <MemoryRouter initialEntries={[b + "/" + tab]}>
          <Routes>
            <Route path="/trips/:id/:tab" element={<Trip />} />
          </Routes>
        </MemoryRouter>
      </QueryClientProvider>,
    );
    await screen.findByText(content, {
      selector: tab === "expenses" ? "b" : tab === "checklist" ? "label" : tab === "chat" ? "p" : "h2",
    });
    expect(screen.queryByRole("alert")).toBeNull();
  });
}
