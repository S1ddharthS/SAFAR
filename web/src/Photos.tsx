import { useState } from "react";
import { Link, useSearchParams } from "react-router-dom";
import { Upload } from "lucide-react";
import {
  base,
  fields,
  useTask,
  useData,
  post,
  patch,
  del,
  Wait,
  http,
  Dialog,
  notify,
  date,
  External,
  maps,
  type Data,
} from "./core";
export function UploadPhotos({ t, day, index }: { t: Data; day?: number; index?: number }) {
  const [skipped, record] = useState<Data[]>([]),
    [progress, set] = useState(0),
    { run, busy } = useTask();
  function send(files: FileList | null) {
    if (!files?.length) return;
    const list = Array.from(files);
    run(async () => {
      const data = new FormData();
      list.forEach((file) => data.append("files", file));
      if (day && index != null) {
        data.append("stop_day", String(day));
        data.append("stop_index", String(index));
      }
      data.append(
        "meta",
        JSON.stringify(list.map((f) => ({ taken_at: new Date(f.lastModified).toISOString() }))),
      );
      set(0);
      record([]);
      const r = await http.post(base(t) + "/photos", data, {
        timeout: 600000,
        onUploadProgress: (e) => set(Math.round((e.progress || 0) * 100)),
      });
      record(r.data.skipped);
      notify(r.data.uploaded.length + " uploaded · " + r.data.skipped.length + " skipped");
    });
  }
  return (
    <div
      className="drop stack compact"
      onDragOver={(e) => e.preventDefault()}
      onDrop={(e) => {
        e.preventDefault();
        send(e.dataTransfer.files);
      }}
    >
      <Upload />
      <b>Drop photos here or choose files</b>
      <small>Trip members can see uploaded photos and their location.</small>
      <div className="line">
        <input
          type="file"
          aria-label="Upload photos"
          accept="image/*"
          multiple
          disabled={busy}
          onChange={(e) => {
            send(e.target.files);
            e.target.value = "";
          }}
        />
        <label className="btn soft">
          Camera
          <input
            hidden
            type="file"
            capture="environment"
            accept="image/*"
            disabled={busy}
            onChange={(e) => {
              send(e.target.files);
              e.target.value = "";
            }}
          />
        </label>
      </div>
      {skipped.map((x, i) => (
        <small key={i}>
          {x.file} · {x.reason}
        </small>
      ))}
      {busy && (
        <>
          <progress value={progress} max={100} />
          {progress === 100 ? "Processing…" : progress + "%"}
        </>
      )}
    </div>
  );
}
export function Photos({ t }: { t: Data }) {
  const q = useData<Data[]>(base(t) + "/photos"),
    me = useData("/me"),
    [index, set] = useState(-1),
    p = q.data?.[index],
    { busy, run } = useTask();
  return (
    <section className="stack">
      <div className="spread">
        <h2>Shared photos</h2>
        <Link className="link" to={base(t) + "/albums"}>
          AI albums →
        </Link>
      </div>
      <UploadPhotos t={t} />
      <Wait q={q} />
      <div className="gallery">
        {q.data?.map((x, i) => (
          <button className="bare" key={x.id} onClick={() => set(i)}>
            <img loading="lazy" alt={x.caption || "Photo by " + x.user.name} src={x.thumb_url || x.url} />
          </button>
        ))}
      </div>
      {p && (
        <Dialog title={p.place_name || "Photo by " + p.user.name} close={() => set(-1)}>
          <img className="full" src={p.url} alt={p.caption} />
          <div className="spread">
            <External url={new URL(p.url, location.origin).href}>Open original ↗</External>
            <button disabled={!index} onClick={() => set(index - 1)}>
              Previous
            </button>
            <span>
              {index + 1} / {q.data!.length}
            </span>
            <button disabled={index === q.data!.length - 1} onClick={() => set(index + 1)}>
              Next
            </button>
          </div>
          <p>
            {date(p.taken_at)} · {p.user.name} · Location from {p.location_source}
          </p>
          {p.lat && <External url={maps(p)}>View location</External>}
          <form
            className="line"
            key={p.id}
            onSubmit={(e) => {
              const v = fields(e);
              run(() => patch("/photos/" + p.id, v), "Caption saved");
            }}
          >
            <input name="caption" defaultValue={p.caption} placeholder="Caption" maxLength={400} />
            <button disabled={busy}>Save</button>
            {(p.user.id === me.data?.id || t.my_role === "owner") && (
              <button
                type="button"
                className="danger"
                onClick={() =>
                  confirm("Delete this photo?") &&
                  run(async () => {
                    await del("/photos/" + p.id);
                    set(-1);
                  })
                }
              >
                Delete
              </button>
            )}
          </form>
        </Dialog>
      )}
    </section>
  );
}
export function Albums({ t }: { t: Data }) {
  const [params, navigate] = useSearchParams(),
    id = params.get("album") || "",
    set = (value: string) => navigate(value ? { album: value } : {}),
    path = base(t) + "/albums",
    q = useData<Data[]>(path, (rows) =>
      rows?.some((a) => ["working", "queued"].includes(a.status)) ? 6000 : false,
    ),
    detail = useData(id ? "/albums/" + encodeURIComponent(id) : ""),
    { busy, run } = useTask(),
    album = detail.data?.album;
  if (id)
    return (
      <section className="stack">
        <div className="spread noPrint">
          <button className="soft" onClick={() => set("")}>
            ← Albums
          </button>
          {album && (
            <div className="line">
              <button
                className="soft"
                onClick={() => {
                  const viewer = document.querySelector<HTMLElement>(".album");
                  if (viewer?.requestFullscreen)
                    void viewer.requestFullscreen().catch(() => notify("Full screen unavailable"));
                }}
              >
                Full screen
              </button>
              <button
                className="soft"
                onClick={() =>
                  run(
                    () => navigator.clipboard.writeText(location.href),
                    "Link copied for trip members",
                    false,
                  )
                }
              >
                Copy member link
              </button>
              <button onClick={() => window.print()}>Print / Save PDF</button>
            </div>
          )}
        </div>
        <Wait q={detail} />
        {album && (
          <div className="album stack">
            <button className="leaveFull" onClick={() => document.exitFullscreen()}>
              Exit full screen
            </button>
            <h1>{detail.data?.title}</h1>
            <p>{detail.data?.subtitle}</p>
            {album.cover && <img className="banner" src={album.cover.url} alt="Album cover" />}
            {album.chapters.map((c: Data, i: number) => (
              <article className="stack" key={i}>
                <small>
                  Chapter {i + 1} · {c.place} · {date(c.date)}
                </small>
                <h2>{c.title}</h2>
                <p>{c.story}</p>
                <div className="grid">
                  {c.photos.map((p: Data) => (
                    <figure key={p.id}>
                      <img src={p.url} alt={p.caption} />
                      <figcaption>
                        {p.caption} · {p.by}
                      </figcaption>
                    </figure>
                  ))}
                </div>
              </article>
            ))}
          </div>
        )}
      </section>
    );
  const running = q.data?.some((a) => ["working", "queued"].includes(a.status));
  return (
    <section className="stack">
      <h2>AI albums</h2>
      <p>Turn the group’s best photos into chapters with stories and captions.</p>
      <div className="line">
        <button
          disabled={busy || running}
          onClick={() =>
            run(async () => {
              await post(path);
            }, "Album generation started")
          }
        >
          Generate album
        </button>
        <Link to={base(t) + "/photos"} className="link">
          Add photos
        </Link>
      </div>
      <Wait q={q} />
      {q.data?.map((a) => (
        <article key={a.id} className="stack panel">
          {a.cover && <img className="banner" src={a.cover.thumb_url} alt="" />}
          <h3>{a.title || "Your travel album"}</h3>
          {a.status === "ready" ? (
            <button
              onClick={() => {
                set(a.id);
              }}
            >
              Read {a.chapter_count} chapters
            </button>
          ) : a.status === "failed" ? (
            <p>{a.error}</p>
          ) : (
            <>
              <progress max={100} value={a.progress} />
              {a.stage} · {a.progress}%
            </>
          )}
          {t.my_role === "owner" && (
            <button
              className="soft"
              onClick={() => confirm("Delete album?") && run(() => del("/albums/" + a.id))}
            >
              Delete album
            </button>
          )}
        </article>
      ))}
    </section>
  );
}
