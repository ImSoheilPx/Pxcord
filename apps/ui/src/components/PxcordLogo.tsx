export function PxcordLogo({
  size = 28,
  badge = false,
  className,
}: {
  size?: number;
  /** When true, renders the full-resolution official mark; when false, renders the compact variant. */
  badge?: boolean;
  className?: string;
}) {
  return (
    <img
      src={badge ? "/icon-512.png" : "/icon-192.png"}
      width={size}
      height={size}
      alt=""
      draggable={false}
      className={className}
      style={{ display: "block", objectFit: "contain" }}
    />
  );
}
