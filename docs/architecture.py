"""Renders docs/architecture.png and docs/cicd.png.

    pip install diagrams   # needs graphviz (brew install graphviz)
    python docs/architecture.py
"""
from pathlib import Path

from diagrams import Cluster, Diagram, Edge
from diagrams.aws.compute import ECR, Fargate
from diagrams.aws.database import RDS
from diagrams.aws.integration import SNS
from diagrams.aws.management import Cloudwatch
from diagrams.aws.network import ALB, InternetGateway, NATGateway
from diagrams.aws.security import ACM, IAM, SecretsManager
from diagrams.aws.storage import S3
from diagrams.onprem.client import Users
from diagrams.onprem.vcs import Github
from diagrams.onprem.ci import GithubActions
from diagrams.onprem.client import User

OUT = Path(__file__).parent

graph = {"fontsize": "22", "bgcolor": "white", "pad": "0.6", "nodesep": "0.7", "ranksep": "1.1", "splines": "spline"}
node = {"fontsize": "13"}
PUBLIC = {"bgcolor": "#E8F5E9", "fontsize": "15"}
PRIVATE = {"bgcolor": "#E3F2FD", "fontsize": "15"}
DATA = {"bgcolor": "#FCE4EC", "fontsize": "15"}
AWS = {"bgcolor": "#FAFAFA", "fontsize": "16"}

# ---------- Runtime architecture ----------
with Diagram("learning-app on AWS (one per environment: staging, production)", show=False,
             filename=str(OUT / "architecture"), outformat="png", direction="LR",
             graph_attr=graph, node_attr=node):
    users = Users("Client")

    with Cluster("AWS region us-east-1", graph_attr=AWS):
        igw = InternetGateway("Internet\ngateway")

        with Cluster("VPC 10.x.0.0/16  (2 availability zones)", graph_attr={"bgcolor": "#FFFFFF", "fontsize": "16"}):
            with Cluster("Public subnets", graph_attr=PUBLIC):
                alb = ALB("ALB\nHTTPS 443\n(80 -> 443)")
                nat = NATGateway("NAT gateway\n1 staging / 2 prod")

            with Cluster("Private subnets", graph_attr=PRIVATE):
                with Cluster("ECS Fargate cluster"):
                    orders = Fargate("orders-api\nDjango :8000")
                    notify = Fargate("notify-svc\nNode :3000")
                with Cluster("Database", graph_attr=DATA):
                    rds = RDS("RDS MySQL 8.4\nprivate, encrypted\nMulti-AZ in prod")

        acm = ACM("ACM\ncertificate")
        with Cluster("Regional services (reached on 443 via NAT)"):
            ecr = ECR("ECR\nimages")
            secrets = SecretsManager("Secrets Manager\nDB password\nDjango key")
            logs = Cloudwatch("CloudWatch\nlogs + alarms")
            sns = SNS("SNS\nalarm topic")

    users >> Edge(label="HTTPS") >> igw >> alb
    acm - Edge(style="dotted") - alb
    alb >> Edge(label="/orders", color="darkgreen") >> orders
    alb >> Edge(label="/notify", color="darkgreen") >> notify
    orders >> Edge(label="3306", color="firebrick") >> rds
    [orders, notify] >> Edge(style="dashed", color="gray") >> nat
    nat >> Edge(style="dashed", color="gray", label="pull image,\nread secrets,\nwrite logs") >> ecr
    nat >> Edge(style="dashed", color="gray") >> secrets
    nat >> Edge(style="dashed", color="gray") >> logs
    logs >> Edge(label="5xx, CPU,\nunhealthy") >> sns

# ---------- CI/CD ----------
with Diagram("CI/CD with GitHub Actions", show=False, filename=str(OUT / "cicd"), outformat="png",
             direction="LR", graph_attr=graph, node_attr=node):
    dev = User("Developer")
    repo = Github("GitHub repo\n(main)")

    with Cluster("Pull request: ci.yml", graph_attr=PRIVATE):
        ci = GithubActions("lint, test,\nbuild images,\nterraform plan")

    with Cluster("Merge to main: deploy.yml", graph_attr=PUBLIC):
        build = GithubActions("build + push\ntag = git SHA")
        stg = GithubActions("staging\nplan, apply,\nsmoke test")
        approve = User("manual\napproval")
        prod = GithubActions("production\nplan, apply,\nsmoke test")

    with Cluster("AWS", graph_attr=AWS):
        oidc = IAM("IAM roles via OIDC\nplan / ecr-push / deploy\n(no stored keys)")
        ecr = ECR("ECR\nimmutable tags")
        state = S3("S3\nTerraform state")
        with Cluster("staging", graph_attr={"bgcolor": "#FFFFFF"}):
            stg_ecs = Fargate("ECS + RDS")
        with Cluster("production", graph_attr={"bgcolor": "#FFFFFF"}):
            prod_ecs = Fargate("ECS + RDS")

    dev >> Edge(label="open PR") >> repo >> ci
    repo >> Edge(label="merge") >> build >> stg >> approve >> prod
    ci >> Edge(style="dashed", color="gray") >> oidc
    build >> Edge(color="darkorange") >> ecr
    stg >> Edge(color="darkgreen") >> stg_ecs
    prod >> Edge(color="darkgreen") >> prod_ecs
    [stg, prod] >> Edge(style="dotted", color="gray") >> state
    dev >> Edge(label="rollback:\nRun workflow with older SHA", style="dashed", color="firebrick") >> build
