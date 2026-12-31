// A chooser can return after removal or disconnection. Its result belongs only to the
// visit that requested it, even when the guest has already joined a different visit.
export class DisplayShare {
  private generation = 0;
  private current?: { track: MediaStreamTrack; release: (track: MediaStreamTrack) => Promise<unknown> };

  get active(): boolean { return !!this.current; }

  stop(): void {
    ++this.generation;
    const old = this.current;
    this.current = undefined;
    if (old) {
      old.track.stop();
      void old.release(old.track).catch(() => undefined);
    }
  }

  async start(
    allowed: () => boolean,
    consent: () => boolean,
    choose: (options: DisplayMediaStreamOptions) => Promise<MediaStream>,
    publish: (track: MediaStreamTrack) => Promise<unknown>,
    release: (track: MediaStreamTrack) => Promise<unknown>,
    changed: () => void,
  ): Promise<void> {
    if (this.active || !allowed() || !consent()) return;
    const attempt = ++this.generation;
    try {
      const stream = await choose({ video: true, audio: false });
      const [track] = stream.getVideoTracks();
      if (!track || track.readyState === 'ended' || attempt !== this.generation || !allowed()) {
        stream.getTracks().forEach(t => t.stop());
        return;
      }
      this.current = { track, release };
      track.onended = () => {
        if (this.current?.track !== track) return;
        this.stop();
        changed();
      };
      changed();
      await publish(track);
      if (attempt !== this.generation) await release(track);
    } catch (error) {
      if (attempt !== this.generation) return;
      this.stop();
      throw error;
    } finally {
      if (attempt === this.generation || !this.active) changed();
    }
  }
}
