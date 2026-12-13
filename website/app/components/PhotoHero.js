// Renders the photo hero. The class names below are a contract with the
// `.hero--photo` block in globals.css, which supplies the absolute-positioned
// image, the scrim (::after), and the light-on-dark overrides for h1,
// .hero-tagline, .hero-location and .hero-rating. Do not rename them.

import Image from 'next/image';

export default function PhotoHero({ photo, children, compact = false }) {
  return (
    <section className={`hero--photo${compact ? ' hero--compact' : ''}`}>
      {photo && (
        <Image
          className="hero-image"
          src={photo.src}
          alt={photo.alt}
          width={photo.width}
          height={photo.height}
          priority
          sizes="100vw"
        />
      )}
      <div className="hero-content">
        {children}
      </div>
    </section>
  );
}
