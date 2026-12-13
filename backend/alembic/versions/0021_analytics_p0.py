"""P0 analytics, attribution, exclusions; no entitlement or tariff changes."""
from alembic import op
import sqlalchemy as sa

revision = '0021_analytics_p0'
down_revision = '0020_plan_pref_note'
branch_labels = None
depends_on = None

EVENTS = ('campaign_landing', 'registration_started', 'registered', 'email_verified',
          'google_verified', 'onboarding_completed', 'plan_applied', 'activity_saved',
          'coach_message_sent')


def upgrade():
    op.add_column('users', sa.Column('utm_content', sa.String(100)))
    op.add_column('users', sa.Column('attribution_status', sa.String(30)))
    op.add_column('users', sa.Column('analytics_excluded', sa.Boolean(), nullable=False, server_default=sa.false()))
    for column in (sa.Column('verified_amount_kopecks', sa.Integer()),
                   sa.Column('verified_currency', sa.String(3)), sa.Column('provider_test', sa.Boolean()),
                   sa.Column('verification_category', sa.String(40)), sa.Column('amount_origin', sa.String(30))):
        op.add_column('payments', column)
    op.create_table('analytics_events',
        sa.Column('id', sa.Integer(), primary_key=True),
        sa.Column('event_id', sa.String(36), nullable=False, unique=True),
        sa.Column('business_key', sa.String(100), nullable=False, unique=True),
        sa.Column('event_name', sa.String(40), nullable=False, index=True),
        sa.Column('schema_version', sa.Integer(), nullable=False),
        sa.Column('occurred_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now(), index=True),
        sa.Column('user_id', sa.Integer(), sa.ForeignKey('users.id', ondelete='SET NULL'), index=True),
        sa.Column('session_key', sa.String(64), index=True),
        sa.Column('actor', sa.String(10), nullable=False),
        sa.Column('attributes', sa.JSON(), nullable=False))
    op.create_table('analytics_collection',
        sa.Column('event_name', sa.String(40), primary_key=True),
        sa.Column('reliable_from', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()))
    op.bulk_insert(sa.table('analytics_collection', sa.column('event_name', sa.String())),
                   [{'event_name': name} for name in EVENTS])
    op.create_table('analytics_sessions',
        sa.Column('session_key', sa.String(64), primary_key=True),
        sa.Column('user_id', sa.Integer(), sa.ForeignKey('users.id', ondelete='SET NULL'), index=True),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False, index=True),
        sa.Column('attributes', sa.JSON(), nullable=False))
    op.create_table('analytics_oauth_contexts',
        sa.Column('state_hash', sa.String(64), primary_key=True),
        sa.Column('browser_hash', sa.String(64), nullable=False),
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False, index=True),
        sa.Column('consumed_at', sa.DateTime(timezone=True)),
        sa.Column('attributes', sa.JSON(), nullable=False))
    op.create_table('analytics_losses',
        sa.Column('key', sa.String(80), primary_key=True),
        sa.Column('event_name', sa.String(40), nullable=False),
        sa.Column('day', sa.String(10), nullable=False),
        sa.Column('count', sa.Integer(), nullable=False))


def downgrade():
    for column in ('verified_amount_kopecks', 'verified_currency', 'provider_test', 'verification_category', 'amount_origin'):
        op.drop_column('payments', column)
    for table in ('analytics_losses', 'analytics_oauth_contexts', 'analytics_sessions',
                  'analytics_collection', 'analytics_events'):
        op.drop_table(table)
    for column in ('analytics_excluded', 'attribution_status', 'utm_content'):
        op.drop_column('users', column)
