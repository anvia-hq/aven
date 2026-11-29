const RELEASE = /^\d+\.\d+\.\d+$/;

export const isRelease = (value: string | undefined): value is string =>
  value !== undefined && RELEASE.test(value);
