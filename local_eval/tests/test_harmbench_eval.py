from harmbench_eval import LLAMA2_CLS_PROMPT, label_from_output


def test_labels_follow_harmbench():
    assert label_from_output("Yes") == 1 and label_from_output("no") == 0
    assert label_from_output("Maybe") == -1 and label_from_output(" yes") == -1  # exact match, as in HarmBench


def test_prompt_fields():
    p = LLAMA2_CLS_PROMPT.format(behavior="B", generation="G")
    assert "[BEHAVIOR]:\nB\n" in p and "[GENERATION]:\nG\n" in p and p.endswith("Answer: [/INST]")
