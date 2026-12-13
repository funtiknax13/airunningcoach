"""python -m app.analytics.export --from YYYY-MM-DD --to-exclusive YYYY-MM-DD --out DIR"""
import argparse
import sys
from datetime import timedelta


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--from', dest='from_date')
    parser.add_argument('--to-exclusive', dest='to_date')
    parser.add_argument('--out')
    parser.add_argument('--include-excluded', action='store_true')
    parser.add_argument('--share', action='store_true')
    parser.add_argument('--weekly', action='store_true')
    parser.add_argument('--retention-days', type=int)
    args = parser.parse_args(argv)
    try:
        from app.core.config import settings
        from app.database import engine
        from app.analytics.report import capture, build
        from app.analytics.archive import directory, lock, write
        out = directory(args.out or settings.ANALYTICS_EXPORT_DIR)
        with lock(out):
            facts = capture(engine, args.include_excluded)
            periods = [(args.from_date, args.to_date)]
            if args.weekly:
                if args.from_date or args.to_date:
                    raise ValueError('weekly cannot be combined with explicit dates')
                monday = facts['as_of'].date() - timedelta(days=facts['as_of'].weekday())
                periods = [((monday - timedelta(days=n)).isoformat(), monday.isoformat()) for n in (7, 35)]
            for start, end in periods:
                report = build(facts, start, end, args.share)
                path = write(report, out, args.retention_days if args.retention_days is not None else settings.ANALYTICS_EXPORT_RETENTION_DAYS,
                             settings.ANALYTICS_APP_VERSION, locked=True)
                print(f'Created private aggregate archive: {path.name}')
        return 0
    except Exception:
        # Exception messages may contain database connection details. Keep CLI safe.
        print('Analytics export failed; no previous successful archive was replaced. Check local configuration and logs.', file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
