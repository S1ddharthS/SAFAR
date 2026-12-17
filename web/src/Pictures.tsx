import { useEffect, useState, type ImgHTMLAttributes } from "react";
import { Link } from "react-router-dom";
import { Expand, MountainSnow, ArrowUpRight } from "lucide-react";
import { base, Dialog, http, type Data, useData, Wait } from "./core";
import "./pictures.css";

// Private media needs the same bearer header as API calls. Never send it to stock image hosts.
export function Media({ src, ...props }: ImgHTMLAttributes<HTMLImageElement> & { src: string }) {
  const privatePhoto = /^\/photos\/[\w-]+\/media\/(thumb|display)(\?scope=manage)?$/.test(src);
  const [loaded, setLoaded] = useState<{ path: string; url: string }>();
  useEffect(() => {
    if (!privatePhoto) return;
    const controller = new AbortController();
    let url = "";
    http
      .get<Blob>(src, { signal: controller.signal, responseType: "blob" })
      .then((r) => {
        if (controller.signal.aborted) return;
        url = URL.createObjectURL(r.data);
        setLoaded({ path: src, url });
      })
      .catch(() => {
        if (!controller.signal.aborted) setLoaded({ path: src, url: "" });
      });
    return () => {
      controller.abort();
      if (url) URL.revokeObjectURL(url);
    };
  }, [src, privatePhoto]);
  if (!privatePhoto) return <img {...props} src={src} />;
  if (loaded?.path !== src) return <span aria-label="Loading photo" />;
  return loaded.url ? <img {...props} src={loaded.url} /> : <small>Photo unavailable</small>;
}

type Picture = { src: string; credit?: string; title: string; original?: string };
function localPicture(place: string): Picture | undefined {
  const match = [
    [/\b(kashmir|srinagar|dal lake)\b/i, "/kashmir.jpg", "Kashmir"],
    [/\b(alleppey|alappuzha|kerala|kumarakom)\b/i, "/trip0.jpg", "Kerala"],
    [/\b(jaipur|hawa mahal)\b/i, "/trip1.jpg", "Jaipur"],
    [/\b(goa|palolem|calangute|panaji)\b/i, "/trip2.jpg", "Goa"],
    [/\bmanali\b/i, "/trip3.jpg", "Manali"],
  ].find(([pattern]) => (pattern as RegExp).test(place));
  return match
    ? { src: String(match[1]), title: String(match[2]), credit: "Destination illustration" }
    : undefined;
}
function picture(item: Data, title: string): Picture {
  return { src: item.image, credit: item.image_credit, title: item.image_title || title };
}
export function dayPictures(day: Data, trip?: Data) {
  const title = day.base || day.title;
  const places: Data[] = day.items || day.stops || [];
  return [
    picture(day, title),
    ...places.filter((i) => i.image).map((i) => picture(i, i.name)),
    localPicture(day.base || trip?.destination || ""),
  ];
}
function coverPictures(trip: Data) {
  const days: Data[] = trip.plan?.days || [];
  return [
    { src: trip.cover_url, credit: trip.cover_credit, title: trip.destination },
    ...days.map((d) => picture(d, d.base || d.title)),
    ...days.flatMap((d) => (d.items || []).filter((p: Data) => p.image).map((p: Data) => picture(p, p.name))),
    localPicture(trip.destination),
  ];
}
function PictureView({
  choices,
  kind,
  expand = true,
}: {
  choices: (Picture | undefined)[];
  kind: string;
  expand?: boolean;
}) {
  const [failed, fail] = useState<string[]>([]),
    [open, set] = useState(false);
  const photo = choices.find((p) => p?.src && !failed.includes(p.src));
  if (!photo)
    return kind === "tripCover" || kind === "dayThumb" ? (
      <div className={"noPicture " + kind} aria-label="No picture available">
        <MountainSnow size={38} />
      </div>
    ) : null;
  const img = (
    <Media
      key={photo.src}
      src={photo.src}
      alt={photo.title}
      loading="lazy"
      onError={() => fail((old) => [...old, photo.src])}
    />
  );
  return (
    <figure className={"picture " + kind}>
      {expand ? (
        <button
          type="button"
          className="bare enlarge"
          aria-label={"Enlarge " + photo.title}
          onClick={() => set(true)}
        >
          {img}
          <span>
            <Expand size={16} />
          </span>
        </button>
      ) : (
        img
      )}
      {photo.credit && <figcaption title={photo.credit}>{photo.credit}</figcaption>}
      {open && (
        <Dialog title={photo.title} close={() => set(false)}>
          <Media
            className="pictureOriginal"
            src={photo.original || photo.src}
            alt={photo.title}
            onError={(e) => {
              if (e.currentTarget.getAttribute("src") !== photo.src) e.currentTarget.src = photo.src;
              else fail((old) => [...old, photo.src]);
            }}
          />
          {photo.credit && <small>{photo.credit}</small>}
        </Dialog>
      )}
    </figure>
  );
}
export function Cover({ trip, expand = false }: { trip: Data; expand?: boolean }) {
  return <PictureView choices={coverPictures(trip)} kind="tripCover" expand={expand} />;
}
export function DayPicture({ day, trip }: { day: Data; trip?: Data }) {
  return <PictureView choices={dayPictures(day, trip)} kind="dayScene" />;
}
export function PlacePicture({ place }: { place: Data }) {
  return (
    <PictureView
      kind="placeScene"
      choices={[
        picture(place, place.name),
        ...(place.photos || []).map((src: string) => ({ title: place.name, src })),
      ]}
    />
  );
}
export function TripPreview({ t }: { t: Data }) {
  const photos = useData<Data[]>(t.photo_count ? base(t) + "/photos" : "");
  const days: Data[] = t.plan?.days || [];
  return (
    <>
      {days.length > 0 && (
        <section className="stack">
          <h3>Trip at a glance</h3>
          <div className="dayPreview">
            {days.map((d) => (
              <Link key={d.day} className="dayRow" to={base(t) + "/plan?day=" + d.day}>
                <PictureView choices={dayPictures(d, t)} kind="dayThumb" expand={false} />
                <div>
                  <small>
                    Day {d.day} · {d.base}
                  </small>
                  <strong>{d.title}</strong>
                </div>
                <ArrowUpRight size={18} />
              </Link>
            ))}
          </div>
        </section>
      )}
      <section className="stack">
        <div className="spread">
          <h3>Trip photos</h3>
          <Link className="link" to={base(t) + "/photos"}>
            {t.photo_count ? "See all (" + t.photo_count + ")" : "Upload photos"} →
          </Link>
        </div>
        <Wait q={photos} />
        {!!photos.data?.length && (
          <div className="photoStrip">
            {photos.data.slice(0, 6).map((p) => (
              <PictureView
                key={p.id}
                kind="memoryThumb"
                choices={[
                  {
                    src: p.thumb_url || p.url,
                    original: p.url,
                    title: p.caption || p.place_name || "Photo by " + p.user.name,
                  },
                ]}
              />
            ))}
          </div>
        )}
      </section>
    </>
  );
}
export function StopPhotos({ stop }: { stop: Data }) {
  if (!stop.photos?.length) return null;
  return (
    <div className="photoStrip">
      {stop.photos.map((src: string, i: number) => (
        <PictureView
          key={src}
          kind="memoryThumb"
          choices={[{ src, title: stop.name + " · Photo " + (i + 1) }]}
        />
      ))}
    </div>
  );
}
// Refresh only while the server is still looking up pictures, with a fixed time limit per visit.
export function useTripImages(id: string) {
  const [started] = useState(Date.now);
  return useData("/trips/" + id, (t) => {
    if (!t || Date.now() - started > 240000) return false;
    const days: Data[] = t.plan?.days || [];
    return (t.images_pending ??
      days.some(
        (d) => (!d.image_checked && !d.image) || d.items?.some((i: Data) => !i.image_checked && !i.image),
      )) ||
      (!t.cover_url && Date.now() - started < 90000)
      ? 15000
      : false;
  });
}
