import { useState } from "react";
import { Link } from "react-router-dom";
import { Upload } from "lucide-react";
import {
  base,
  fields,
  useTask,
  useData,
  post,
  del,
  Wait,
  http,
  Dialog,
  notify,
  date,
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
      <small>Uploads are private until you choose the audience in Review my uploads.</small>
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
import { Media } from "./Pictures";
export function Photos({ t }: { t: Data }) {
  const path = base(t) + "/photos",
    [review, toggle] = useState(false),
    [page, setPage] = useState(0),
    [index, set] = useState(-1);
  const gallery = useData<Data[]>(review ? "" : path),
    mine = useData(review ? path + "/review?status=all&limit=40&offset=" + 40 * page : ""),
    { run, busy } = useTask();
  const rows: Data[] = review ? mine.data?.items || [] : gallery.data || [],
    p = rows[index];
  return (
    <section className="stack">
      <div className="spread">
        <h2>Shared photos</h2>
        <Link className="link" to={base(t) + "/albums"}>
          AI albums →
        </Link>
      </div>
      <UploadPhotos t={t} />
      <div className="line">
        <button className={review ? "soft" : ""} onClick={() => toggle(false)}>
          Shared with me
        </button>
        <button
          className={review ? "" : "soft"}
          onClick={() => {
            setPage(0);
            toggle(true);
          }}
        >
          Review my uploads ({t.pending_review_count || 0} pending)
        </button>
      </div>
      <Wait q={review ? mine : gallery} />
      {review && (
        <p>Open a photo to choose who can see it. Select yourself to include it in your own album.</p>
      )}
      <div className="gallery">
        {rows.map((x, i) => (
          <div key={x.id}>
            <button className="bare" onClick={() => set(i)}>
              <Media src={x.thumb_url || x.url} alt={x.caption || "Photo by " + x.user.name} />
            </button>
            {review && (
              <small>
                {x.state} · {x.recipient_ids.length} selected
              </small>
            )}
          </div>
        ))}
      </div>
      {review && (
        <div className="line">
          <button disabled={!page} onClick={() => setPage(page - 1)}>
            Previous page
          </button>
          <button
            disabled={!mine.data || mine.data.total <= (page + 1) * 40}
            onClick={() => setPage(page + 1)}
          >
            Next page
          </button>
        </div>
      )}
      {p && (
        <Dialog title={p.place_name || "Photo by " + p.user.name} close={() => set(-1)}>
          <Media className="full" src={p.url} alt={p.caption || p.place_name} />
          <div className="spread">
            <button disabled={!index} onClick={() => set(index - 1)}>
              Previous
            </button>
            {index + 1} / {rows.length}
            <button disabled={index === rows.length - 1} onClick={() => set(index + 1)}>
              Next
            </button>
          </div>
          <p>
            {date(p.taken_at)} · {p.user.name} · {p.caption}
          </p>
          {review && (
            <form
              className="stack"
              key={p.id}
              onSubmit={(e) => {
                const recipient_ids = new FormData(e.currentTarget).getAll("recipient");
                const v = fields(e);
                run(async () => {
                  await http.put(path + "/" + p.id + "/audience", {
                    recipient_ids,
                    category: recipient_ids.length ? v.category : "private",
                    expected_version: p.version,
                    caption: v.caption,
                    export_allowed: !!recipient_ids.length && !!v.export,
                  });
                  set(-1);
                }, "Visibility saved");
              }}
            >
              <label>
                Caption
                <input name="caption" maxLength={400} defaultValue={p.caption} />
              </label>
              <label>
                Category
                <select
                  name="category"
                  defaultValue={["unreviewed", "private"].includes(p.category) ? "people" : p.category}
                >
                  {["people", "group", "scenery", "document"].map((k) => (
                    <option key={k}>{k}</option>
                  ))}
                </select>
              </label>
              <strong>Who can view this photo?</strong>
              <div className="line">
                {t.members.map((m: Data) => (
                  <label className="check" key={m.id}>
                    <input
                      type="checkbox"
                      name="recipient"
                      value={m.id}
                      defaultChecked={p.recipient_ids.includes(m.id)}
                    />
                    {m.name}
                  </label>
                ))}
              </div>
              <small>Leave everyone unchecked to keep this upload private.</small>
              <label className="check">
                <input name="export" type="checkbox" defaultChecked={p.export_allowed} />
                Allow PDF export by selected travellers
              </label>
              <div className="line">
                <button disabled={busy}>Save visibility</button>
                <button
                  className="danger"
                  type="button"
                  disabled={busy}
                  onClick={() =>
                    confirm("Delete this upload?") &&
                    run(async () => {
                      await del("/photos/" + p.id);
                      set(-1);
                    })
                  }
                >
                  Delete
                </button>
              </div>
            </form>
          )}
        </Dialog>
      )}
    </section>
  );
}
export function Albums({ t }: { t: Data }) {
  const path = base(t) + "/album/me",
    q = useData(path, (d) => (["queued", "working", "stale"].includes(d?.state) ? 5000 : false)),
    a = q.data,
    album = a?.manifest,
    { run, busy } = useTask();
  const [id, set] = useState(""),
    pdf = useData(id ? "/album-exports/" + id : "", (d) =>
      d && !["ready", "failed", "revoked"].includes(d.status) ? 4000 : false,
    );
  return (
    <section className="stack">
      <h2>AI albums</h2>
      <Wait q={q} />
      {a && (
        <>
          <h3>My Yaadein album</h3>
          <p>
            {a.stage} · {a.visible_count} visible photos · {a.exportable_count} available for PDF
          </p>
          {a.error && <p>{a.error}</p>}
          <div className="line">
            <Link className="link" to={base(t) + "/photos"}>
              Review photos
            </Link>
            {a.trip_status === "ended" && !["working", "queued"].includes(a.state) && (
              <button disabled={busy} onClick={() => run(() => post(path + "/retry"), "Album queued")}>
                Rebuild album
              </button>
            )}
            {album && a.exportable_count > 0 && (
              <button disabled={busy} onClick={() => run(async () => set((await post(path + "/export")).id))}>
                Prepare PDF
              </button>
            )}
          </div>
          <Wait q={pdf} />
          {pdf.data?.download_url ? (
            <button
              onClick={() =>
                run(
                  async () => {
                    const r = await http.get("/album-exports/" + id + "/pdf", { responseType: "blob" });
                    const link = document.createElement("a");
                    link.href = URL.createObjectURL(r.data);
                    link.download = "Safar-Yaadein.pdf";
                    link.click();
                    setTimeout(() => URL.revokeObjectURL(link.href), 1000);
                  },
                  "",
                  false,
                )
              }
            >
              Download PDF
            </button>
          ) : (
            pdf.data && <p>PDF · {pdf.data.error || pdf.data.status}</p>
          )}
          {album && (
            <div className="album stack">
              <h3>{album.cover?.title || a.trip_title}</h3>
              {album.cover?.url && <Media src={album.cover.url} alt="Album cover" />}
              {album.chapters?.map((c: Data, i: number) => (
                <article className="stack" key={i}>
                  <h3>{c.title}</h3>
                  <p>{c.story}</p>
                  <div className="grid">
                    {c.photos.map((p: Data) => (
                      <figure key={p.photo_id}>
                        <Media src={p.url} alt={p.caption} />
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
        </>
      )}
    </section>
  );
}
